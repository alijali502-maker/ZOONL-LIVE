import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:printing/printing.dart';
import 'core/backend.dart';
import 'core/zoonl_topup_receipt.dart';
import 'core/zoonl_theme.dart';
import 'owner_agency_review_screen.dart';
import 'agency_host_portals_screen.dart';
import 'host_verification_screen.dart';
import 'admin_actions_panel.dart';
import 'profile_social_wallet_screen.dart';
import 'svip_store_screen.dart';
import 'owner_earning_settings_screen.dart' show OwnerEarningSettingsScreen;



const Color _bg = Color(0xFFFFFBF7);
const Color _panel = Color(0xFFFFFFFF);
const Color _raised = Color(0xFFECE3F5);
const Color _gold = Color(0xFF67D7D0);
const Color _teal = Color(0xFFF0C9DA);
const Color _muted = Color(0xFF8A8191);
const Color _portalText = Color(0xFF51465A);
const Color _portalBorder = Color(0xFFE8DDEB);

class RolePortalGateScreen extends StatefulWidget {
  const RolePortalGateScreen({super.key});
  @override
  State<RolePortalGateScreen> createState() => _RolePortalGateScreenState();
}

class _RolePortalGateScreenState extends State<RolePortalGateScreen> {
  bool loading = true;
  bool owner = false;
  final Map<String, bool> adminPermissions = {};
  String? error;

  // Keep these keys aligned with the permission keys enforced by Supabase.
  static const Map<String, String> permissionLabels = {
    'manage_users': 'User Management',
    'manage_topups': 'Top-up Management',
    'review_hosts': 'Host Review',
    'send_notifications': 'Official Notifications',
    'view_reports': 'Reports & Analytics',
    'manage_rooms': 'Live Room Moderation',
  };

  @override
  void initState() {
    super.initState();
    _verifyAccess();
  }

  Future<void> _verifyAccess() async {
    try {
      final bool isOwner = await Backend.isZoonlOwner();
      final Map<String, bool> permissions = {};
      if (!isOwner) {
        for (final key in permissionLabels.keys) {
          permissions[key] = await Backend.isZoonlAdminAllowed(key);
        }
      }
      if (!mounted) return;
      setState(() {
        owner = isOwner;
        adminPermissions.addAll(permissions);
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool admin = adminPermissions.values.any((v) => v);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Official Control Portals')),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: _gold))
          : error != null
              ? _message('Verification unavailable', error!)
              : owner
                  ? const OwnerMasterPortalScreen()
                  : admin
                      ? AdminOperationsPortalScreen(permissions: adminPermissions)
                      : _message(
                          'No privileged access',
                          'This account has no Owner or Admin permission. Public ZOONL ID is not used to grant portal access.',
                        ),
    );
  }

  Widget _message(String title, String detail) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: _panel,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _gold.withOpacity(.35)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.shield_outlined, color: _gold, size: 42),
              const SizedBox(height: 14),
              Text(title, style: const TextStyle(color: _portalText, fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(detail, textAlign: TextAlign.center, style: const TextStyle(color: _muted, height: 1.5)),
            ]),
          ),
        ),
      );
}

class OwnerMasterPortalScreen extends StatefulWidget {
  const OwnerMasterPortalScreen({super.key});
  @override
  State<OwnerMasterPortalScreen> createState() => _OwnerMasterPortalScreenState();
}

class _OwnerMasterPortalScreenState extends State<OwnerMasterPortalScreen> {
  int selected = 0;
  bool loading = false;
  String? error;
  List<Map<String, dynamic>> records = const [];
  final TextEditingController search = TextEditingController();

  static const List<_PortalSection> sections = [
    _PortalSection('Overview', Icons.dashboard_outlined),
    _PortalSection('Admin Registry', Icons.admin_panel_settings_outlined),
    _PortalSection('Agency Registry', Icons.business_outlined),
    _PortalSection('User Directory', Icons.people_outline),
    _PortalSection('Wallet Accounts', Icons.account_balance_wallet_outlined),
    _PortalSection('Top-up & Transactions', Icons.receipt_long_outlined),
    _PortalSection('Gift Catalogue', Icons.card_giftcard_outlined),
    _PortalSection('Live Operations', Icons.live_tv_outlined),
    _PortalSection('Security & Audit', Icons.security_outlined),
    _PortalSection('Owner Settings', Icons.settings_outlined),
    _PortalSection('Manual Top-up Requests', Icons.payments_outlined),
    _PortalSection('Payment Channels', Icons.account_balance_outlined),
    _PortalSection('Withdrawal Requests', Icons.request_quote_outlined),
    _PortalSection('Host Verification', Icons.verified_user_outlined),
    _PortalSection('Store & Cosmetics', Icons.storefront_outlined),
    _PortalSection('SVIP Membership', Icons.diamond_outlined),
    _PortalSection('Host Applications', Icons.how_to_reg_outlined),
    _PortalSection('Earning Rules & Salary', Icons.monetization_on_outlined),
    _PortalSection('Top-up Agents', Icons.support_agent_outlined),
    _PortalSection('User Reports', Icons.flag_outlined),
    _PortalSection('Agency Statements', Icons.archive_outlined),
  ];

  static const List<String> _portalTables = [
    '',
    'admin_roles',
    'agency_applications',
    'profiles',
    'wallets',
    'wallet_transactions',
    'gifts',
    'live_rooms',
    'admin_audit_logs',
    'owner_control_settings',
    'manual_topup_requests',
    'manual_topup_payment_channels',
    'withdrawal_requests',
    'host_verification_submissions',
    '',
    '',
    'host_applications',
    '',
    '',
    'user_reports',
    'agency_monthly_statements',
  ];

  String get _table => _portalTables[selected];

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _manageOfficialAdmin() async {
    final zoonlId = TextEditingController();
    final maxCoins = TextEditingController(text: '0');
    final dailyLimit = TextEditingController(text: '0');
    var action = 'create';
    final permissions = <String, bool>{
      'manage_topups': false,
      'review_hosts': false,
      'manage_users': false,
      'send_notifications': false,
      'view_reports': false,
      'manage_rooms': false,
    };

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('Official Admin Control'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: zoonlId,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Target ZOONL ID'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: action,
                    decoration: const InputDecoration(labelText: 'Action'),
                    items: const [
                      DropdownMenuItem(value: 'create', child: Text('Create Admin')),
                      DropdownMenuItem(value: 'update', child: Text('Update Permissions')),
                      DropdownMenuItem(value: 'revoke', child: Text('Revoke Admin')),
                    ],
                    onChanged: (value) => setDialogState(() => action = value ?? 'create'),
                  ),
                  if (action != 'revoke') ...[
                    const SizedBox(height: 12),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Permissions', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    for (final entry in permissions.entries)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: entry.value,
                        title: Text(entry.key.replaceAll('_', ' ')),
                        onChanged: (value) => setDialogState(
                          () => permissions[entry.key] = value ?? false,
                        ),
                      ),
                    TextField(
                      controller: maxCoins,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Max coins per top-up (0 = no limit)'),
                    ),
                    TextField(
                      controller: dailyLimit,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Daily top-up coin limit (0 = no limit)'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('APPLY'),
            ),
          ],
        ),
      ),
    );

    try {
      if (result != true) return;
      final id = zoonlId.text.trim();
      if (id.isEmpty || !RegExp(r'^[0-9]+$').hasMatch(id)) {
        throw ArgumentError('Enter a valid numeric ZOONL ID.');
      }
      final maxValue = int.tryParse(maxCoins.text.trim()) ?? -1;
      final dailyValue = int.tryParse(dailyLimit.text.trim()) ?? -1;
      if (permissions['manage_topups'] == true &&
          (maxValue <= 0 || dailyValue <= 0 || dailyValue < maxValue)) {
        throw ArgumentError('For Admin Top-up, set a positive per-transaction limit and a daily limit equal to or greater than it. Only the Owner is unlimited.');
      }
      if (maxValue < 0 || dailyValue < 0) {
        throw ArgumentError('Top-up limits must be zero or positive numbers.');
      }
      final rawResult = await Backend.client.rpc(
        'owner_manage_official_admin',
        params: {
          'p_zoonl_id': id,
          'p_action': action,
          'p_permissions': action == 'revoke' ? <String, bool>{} : permissions,
          'p_max_coins_per_transaction': maxValue,
          'p_daily_coin_limit': dailyValue,
        },
      );
      final adminResult = rawResult is Map
          ? Map<String, dynamic>.from(rawResult)
          : <String, dynamic>{};
      if (mounted) {
        final officialId = (adminResult['official_admin_id'] ?? '').toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            action == 'revoke'
                ? 'Admin access revoked for ZOONL ID $id.'
                : 'Admin $action completed • ${officialId.isEmpty ? 'Official ID unavailable' : 'Official Admin ID: $officialId'}',
          )),
        );
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Admin update failed: $error')),
        );
      }
    } finally {
      zoonlId.dispose();
      maxCoins.dispose();
      dailyLimit.dispose();
    }
  }

  Future<void> _setUserRestriction(
    Map<String, dynamic> user,
    bool blocked,
  ) async {
    final zoonlId = (user['zoonl_id'] ?? '').toString();
    if (zoonlId.isEmpty) return;
    final reason = TextEditingController(
      text: blocked ? (user['block_reason'] ?? '').toString() : '',
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text(blocked ? 'Permanently restrict account' : 'Lift account restriction'),
        content: blocked
            ? TextField(
                controller: reason,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Reason (shown to the account owner)',
                ),
              )
            : const Text('This will restore access subject to all other account rules.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(blocked ? 'BLOCK ACCOUNT' : 'LIFT BLOCK'),
          ),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      final raw = await Backend.client.rpc(
        'owner_set_user_restriction',
        params: {
          'p_zoonl_id': zoonlId,
          'p_blocked': blocked,
          'p_reason': blocked ? reason.text.trim() : null,
        },
      );
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (result['success'] != true) {
        throw StateError('The server did not confirm the moderation change.');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            blocked
                ? 'ZOONL ID $zoonlId is now restricted.'
                : 'Restriction lifted for ZOONL ID $zoonlId.',
          )),
        );
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Account moderation failed: $error')),
        );
      }
    } finally {
      reason.dispose();
    }
  }

  Future<void> _reviewUserReport(
    Map<String, dynamic> report,
    String status,
  ) async {
    final reportId = (report['id'] ?? '').toString();
    if (reportId.isEmpty) return;
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text('Mark report ${status.toUpperCase()}'),
        content: TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Review note for the reporter (optional)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(status.toUpperCase()),
          ),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      await Backend.client.rpc(
        'admin_review_user_report',
        params: {
          'p_report_id': reportId,
          'p_status': status,
          'p_review_note': note.text.trim().isEmpty ? null : note.text.trim(),
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Report marked ${status.toUpperCase()}.')),
        );
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Report review failed: $error')),
        );
      }
    } finally {
      note.dispose();
    }
  }

  Future<void> _reviewHostApplication(
    Map<String, dynamic> application,
    String decision,
  ) async {
    final id = (application['id'] ?? '').toString();
    if (id.isEmpty) return;
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text('${decision == 'approved' ? 'Approve' : 'Reject'} host registration'),
        content: TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Review note (optional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(decision.toUpperCase())),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      final result = await Backend.client.rpc(
        'owner_review_host_application',
        params: {
          'p_application_id': id,
          'p_decision': decision,
          'p_review_note': note.text.trim(),
        },
      );
      if (!mounted) return;
      final agencyCode = result is Map ? (result['agency_code'] ?? '').toString() : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(decision == 'approved'
            ? (agencyCode.isEmpty ? 'Host approved.' : 'Host approved and added to Agency $agencyCode.')
            : 'Host application rejected.')),
      );
      await _loadRecords();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Host application review failed: $error')),
        );
      }
    } finally {
      note.dispose();
    }
  }

  Future<void> _previewHostVerification(Map<String, dynamic> submission) async {
    final paths = <String>[
      (submission['id_front_path'] ?? '').toString(),
      (submission['id_back_path'] ?? '').toString(),
      (submission['selfie_with_id_path'] ?? '').toString(),
    ];
    if (paths.any((path) => path.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('One or more private ID files are missing.')),
      );
      return;
    }
    try {
      final urls = await Future.wait(paths.map((path) =>
          Backend.client.storage.from('host-kyc-private').createSignedUrl(path, 300)));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: _panel,
          child: SizedBox(
            width: 560,
            height: MediaQuery.of(context).size.height * .82,
            child: Column(children: [
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text('PRIVATE HOST ID REVIEW',
                    style: TextStyle(color: _gold, fontWeight: FontWeight.w900)),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    for (int i = 0; i < urls.length; i++) ...[
                      Text(
                        ['ID FRONT', 'ID BACK', 'SELFIE WITH ID'][i],
                        style: const TextStyle(color: _muted, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: 190,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F1921),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            urls[i],
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Center(
                              child: Text('Private image preview unavailable',
                                  style: TextStyle(color: _muted)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ],
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('CLOSE'),
              ),
            ]),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Private ID preview failed: $error')),
        );
      }
    }
  }

  Future<void> _reviewHostVerification(
    Map<String, dynamic> submission,
    String decision,
  ) async {
    final id = (submission['id'] ?? '').toString();
    if (id.isEmpty) return;
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text('${decision == 'approved' ? 'Approve' : 'Reject'} host verification'),
        content: TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Review note (optional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(decision.toUpperCase())),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      await Backend.client.rpc(
        'owner_review_host_verification',
        params: {
          'p_submission_id': id,
          'p_decision': decision,
          'p_review_note': note.text.trim(),
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Host verification $decision. User notification sent.')),
        );
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Host verification review failed: $error')),
        );
      }
    } finally {
      note.dispose();
    }
  }

  Future<void> _editTopupChannel([Map<String, dynamic>? existing]) async {
    final label = TextEditingController(text: (existing?['label'] ?? '').toString());
    final country = TextEditingController(text: (existing?['country'] ?? 'United Arab Emirates').toString());
    final paymentMethod = TextEditingController(text: (existing?['payment_method'] ?? '').toString());
    final accountName = TextEditingController(text: (existing?['account_name'] ?? '').toString());
    final accountNumber = TextEditingController(text: (existing?['account_number'] ?? '').toString());
    final whatsapp = TextEditingController(text: (existing?['whatsapp_number'] ?? '').toString());
    final instructions = TextEditingController(text: (existing?['instructions'] ?? '').toString());
    List<Map<String, dynamic>> agencies = [];
    try {
      final rows = await Backend.client.from('agencies')
          .select('id,agency_name,agency_code,agency_type')
          .eq('agency_status', 'approved')
          .order('agency_name');
      agencies = List<Map<String, dynamic>>.from(rows);
    } catch (_) {}
    var agencyId = (existing?['agency_id'] ?? '').toString();
    if (agencyId.isNotEmpty && !agencies.any((a) => a['id'].toString() == agencyId)) {
      agencyId = '';
    }
    var active = existing?['is_active'] != false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: _panel,
          title: Text(existing == null ? 'Add Payment Channel' : 'Edit Payment Channel',
              style: const TextStyle(color: _portalText, fontWeight: FontWeight.w900)),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: label, decoration: const InputDecoration(labelText: 'Channel label')),
                TextField(controller: country, decoration: const InputDecoration(labelText: 'Country')),
                TextField(controller: paymentMethod, decoration: const InputDecoration(labelText: 'Payment method')),
                TextField(controller: accountName, decoration: const InputDecoration(labelText: 'Account holder name')),
                TextField(controller: accountNumber, decoration: const InputDecoration(labelText: 'Account number / IBAN')),
                TextField(controller: whatsapp, keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'WhatsApp number (optional)')),
                TextField(controller: instructions, minLines: 2, maxLines: 4,
                    decoration: const InputDecoration(labelText: 'Payment instructions (optional)')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: agencyId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Assign to agency (optional)'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Platform / Owner channel')),
                    for (final agency in agencies)
                      DropdownMenuItem(
                        value: agency['id'].toString(),
                        child: Text(agency['agency_name'].toString() + ' • ' + agency['agency_code'].toString()),
                      ),
                  ],
                  onChanged: (value) => setDialogState(() => agencyId = value ?? ''),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: active,
                  onChanged: (value) => setDialogState(() => active = value),
                  title: const Text('Channel active'),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () {
              if (label.text.trim().length < 2 || country.text.trim().isEmpty ||
                  paymentMethod.text.trim().length < 2 || accountName.text.trim().length < 2 ||
                  accountNumber.text.trim().length < 3) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Complete the channel label, country, payment method and account details.')),
                );
                return;
              }
              Navigator.pop(dialogContext, true);
            }, child: const Text('SAVE CHANNEL')),
          ],
        ),
      ),
    );
    try {
      if (confirmed != true) return;
      await Backend.client.rpc('owner_upsert_manual_topup_channel', params: {
        'p_id': existing?['id'],
        'p_label': label.text.trim(),
        'p_country': country.text.trim(),
        'p_payment_method': paymentMethod.text.trim(),
        'p_account_name': accountName.text.trim(),
        'p_account_number': accountNumber.text.trim(),
        'p_whatsapp_number': whatsapp.text.trim().isEmpty ? null : whatsapp.text.trim(),
        'p_instructions': instructions.text.trim().isEmpty ? null : instructions.text.trim(),
        'p_agency_id': agencyId.isEmpty ? null : agencyId,
        'p_is_active': active,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(existing == null ? 'Payment channel added.' : 'Payment channel updated.')),
        );
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Payment channel could not be saved: $error')),
      );
    } finally {
      label.dispose();
      country.dispose();
      paymentMethod.dispose();
      accountName.dispose();
      accountNumber.dispose();
      whatsapp.dispose();
      instructions.dispose();
    }
  }

  Future<void> _toggleTopupChannel(Map<String, dynamic> row) async {
    try {
      await Backend.client.rpc('owner_upsert_manual_topup_channel', params: {
        'p_id': row['id'],
        'p_label': row['label'],
        'p_country': row['country'],
        'p_payment_method': row['payment_method'],
        'p_account_name': row['account_name'],
        'p_account_number': row['account_number'],
        'p_whatsapp_number': row['whatsapp_number'],
        'p_instructions': row['instructions'],
        'p_agency_id': row['agency_id'],
        'p_is_active': row['is_active'] != true,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(row['is_active'] == true ? 'Payment channel disabled.' : 'Payment channel enabled.')),
        );
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Payment channel status could not be changed: $error')),
      );
    }
  }

  Future<void> _previewManualTopupReceipt(Map<String, dynamic> request) async {
    final path = (request['receipt_path'] ?? '').toString();
    if (path.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This request has no uploaded payment slip.')),
      );
      return;
    }
    try {
      final signedUrl = await Backend.client.storage
          .from('topup-receipts-private')
          .createSignedUrl(path, 900);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('Manual Top-up Payment Slip'),
          content: SizedBox(
            width: 440,
            child: InteractiveViewer(
              child: Image.network(
                signedUrl,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Text('Uploaded payment slip could not be displayed.'),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CLOSE')),
          ],
        ),
      );
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Payment slip could not be opened: $error')),
      );
    }
  }

  Future<void> _reviewManualTopup(
    Map<String, dynamic> request,
    String decision,
  ) async {
    final requestId = (request['id'] ?? '').toString();
    if (requestId.isEmpty) return;
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text('${decision == 'approved' ? 'Approve' : 'Reject'} top-up'),
        content: TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Review note (optional)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(decision.toUpperCase()),
          ),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      await Backend.client.rpc(
        'owner_review_manual_topup_request',
        params: {
          'p_request_id': requestId,
          'p_decision': decision,
          'p_review_note': note.text.trim(),
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Top-up request $decision.')),
        );
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Top-up review failed: $error')),
        );
      }
    } finally {
      note.dispose();
    }
  }

  Future<void> _editGiftPrice(Map<String, dynamic> gift) async {
    final id = (gift['id'] ?? '').toString();
    final price = TextEditingController(text: (gift['coin_price'] ?? '').toString());
    if (id.isEmpty) {
      price.dispose();
      return;
    }
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text('Edit ${gift['gift_name'] ?? 'Gift'} Price'),
        content: TextField(
          controller: price,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Coin price'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('SAVE PRICE'),
          ),
        ],
      ),
    );
    try {
      if (result != true) return;
      final value = int.tryParse(price.text.trim());
      if (value == null || value < 0) {
        throw ArgumentError('Enter a valid non-negative coin price.');
      }
      await Backend.client.rpc(
        'owner_update_gift_price',
        params: {'p_gift_id': id, 'p_coin_price': value},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gift price updated.')),
        );
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gift price update failed: $error')),
        );
      }
    } finally {
      price.dispose();
    }
  }

  Future<void> _reviewWithdrawal(
    Map<String, dynamic> request,
    String decision,
  ) async {
    final id = request['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final note = TextEditingController();
    final reference = TextEditingController();
    final needsReference = decision == 'paid';
    final payoutDetails = request['payout_details'] is Map
        ? Map<String, dynamic>.from(request['payout_details'] as Map)
        : <String, dynamic>{};
    final payoutSummary = payoutDetails.entries
        .map((entry) => '${entry.key}: ${entry.value}')
        .join('\n');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text('Mark withdrawal ${decision.toUpperCase()}'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Gross requested: ${request['amount'] ?? 0} ${request['currency'] ?? ''}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text('Withdrawal fee (1%): ${request['fee_amount'] ?? 0} ${request['currency'] ?? ''}'),
              Text(
                'Net amount to send: ${request['net_amount'] ?? request['amount'] ?? 0} ${request['currency'] ?? ''}',
                style: const TextStyle(fontWeight: FontWeight.w900, color: Colors.teal),
              ),
              Text('Payout method: ${request['payout_method'] ?? ''}'),
              Text(
                'Processing target: within 24 hours • Due: ${request['processing_due_at'] ?? 'Not recorded'}',
                style: const TextStyle(fontSize: 11, color: _muted),
              ),
              if (payoutSummary.isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 10, bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: _raised, borderRadius: BorderRadius.circular(10)),
                  child: SelectableText(payoutSummary, style: const TextStyle(fontSize: 11, color: _portalText)),
                ),
              if (needsReference)
                TextField(
                  controller: reference,
                  decoration: const InputDecoration(labelText: 'Actual payout provider reference (required)'),
                ),
              TextField(
                controller: note,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Owner review note'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          FilledButton(
            onPressed: () {
              if (needsReference && reference.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter the real payout reference before marking paid.')),
                );
                return;
              }
              Navigator.pop(dialogContext, true);
            },
            child: Text(decision.toUpperCase()),
          ),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      await Backend.client.rpc('owner_review_zoonl_withdrawal', params: {
        'p_request_id': id,
        'p_decision': decision,
        'p_note': note.text.trim(),
        'p_provider_reference': reference.text.trim(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Withdrawal request updated: ${decision.toUpperCase()}')),
      );
      await _loadRecords();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Withdrawal review failed: $error')),
      );
    } finally {
      note.dispose();
      reference.dispose();
    }
  }

  Future<void> _ownerTopupUserWallet() async {
    final zoonlId = TextEditingController();
    final amount = TextEditingController();
    Map<String, dynamic>? target;
    var rate = 0.0;
    try {
      final rateRaw = await Backend.client.rpc('get_public_zoonl_coin_rate');
      final rateData = rateRaw is Map ? Map<String, dynamic>.from(rateRaw) : <String, dynamic>{};
      rate = (rateData['coins_per_usd'] as num?)?.toDouble() ?? 0;
      final values = await showDialog<Map<String, String>>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('OWNER DIRECT USER TOP-UP'),
          content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Owner has no daily or per-transaction top-up limit. Official rate: 1 USD = ${rate.toStringAsFixed(0)} Coins'),
            TextField(controller: zoonlId, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Recipient ZOONL ID')),
            TextField(controller: amount, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Coins to credit')),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, {
              'id': zoonlId.text.trim(), 'coins': amount.text.trim(),
            }), child: const Text('SEARCH USER')),
          ],
        ),
      );
      if (values == null) return;
      final id = values['id'] ?? '';
      final coins = int.tryParse(values['coins'] ?? '');
      if (!RegExp(r'^[0-9]+
    final zoonlId = TextEditingController();
    List<Map<String, dynamic>> agencies = [];
    try {
      final rows = await Backend.client.from('agencies')
          .select('id,agency_name,agency_code,agency_type')
          .eq('agency_status', 'approved')
          .inFilter('agency_type', ['topup', 'both'])
          .order('agency_name');
      agencies = List<Map<String, dynamic>>.from(rows);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Top-up agencies could not load: $error')));
      zoonlId.dispose();
      return;
    }
    if (agencies.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No approved Top-up or Combined agency is available.')));
      zoonlId.dispose();
      return;
    }
    var agencyId = agencies.first['id'].toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('Assign Official Top-up Agent'),
          content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: agencyId, isExpanded: true,
              decoration: const InputDecoration(labelText: 'Approved agency'),
              items: agencies.map((agency) => DropdownMenuItem(
                value: agency['id'].toString(),
                child: Text('${agency['agency_name']} • ${agency['agency_code']}'),
              )).toList(),
              onChanged: (value) => setDialogState(() => agencyId = value ?? agencyId),
            ),
            TextField(controller: zoonlId, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Agent ZOONL ID')),
            const SizedBox(height: 6),
            const Text('A separate numeric Official Top-up ID is generated. The existing ZOONL / streamer ID stays unchanged.',
              style: TextStyle(color: _muted, fontSize: 11)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () {
              if (zoonlId.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter the agent ZOONL ID.')));
                return;
              }
              Navigator.pop(dialogContext, true);
            }, child: const Text('ASSIGN AGENT')),
          ],
        ),
      ),
    );
    try {
      if (confirmed != true) return;
      final result = await Backend.client.rpc('owner_assign_topup_agent', params: {
        'p_agency_id': agencyId,
        'p_agent_zoonl_id': zoonlId.text.trim(),
      });
      final data = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Top-up agent assigned. Official ID: ${data['official_topup_id'] ?? 'created'}')));
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Top-up agent assignment failed: $error')));
    } finally {
      zoonlId.dispose();
    }
  }

  Future<void> _allocateTopupStock(Map<String, dynamic> agent) async {
    final amount = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text('Allocate coins • ID ${agent['official_topup_id']}'),
        content: TextField(controller: amount, keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Coins to add to agent stock')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          FilledButton(onPressed: () {
            final value = int.tryParse(amount.text.trim());
            if (value == null || value <= 0) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid coin amount.')));
              return;
            }
            Navigator.pop(dialogContext, true);
          }, child: const Text('ALLOCATE')),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      final raw = await Backend.client.rpc('owner_allocate_topup_agent_coins', params: {
        'p_member_id': agent['member_id'],
        'p_coins': int.parse(amount.text.trim()),
      });
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (result['success'] != true) throw StateError('The server did not confirm stock allocation.');
      if (mounted) {
        final receiptNo = 'ZNL-STOCK-${DateTime.now().toUtc().millisecondsSinceEpoch}';
        await showZoonlTopupConfirmation(context,
          title: 'Agency top-up stock allocated successfully',
          transactionNo: (result['transaction_id'] ?? receiptNo).toString(),
          recipientName: (agent['display_name'] ?? 'Top-up Agent').toString(),
          recipientId: (agent['zoonl_id'] ?? '—').toString(),
          agencyName: (agent['agency_name'] ?? 'Agency').toString(),
          coins: amount.text.trim(),
          source: 'Owner',
          balance: (result['topup_balance_coins'] ?? 'Updated').toString(),
        );
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Top-up stock allocation failed: $error')));
    } finally {
      amount.dispose();
    }
  }



  Future<void> _setTopupAgentCommission(Map<String, dynamic> agent) async {
    final controller = TextEditingController(text: (agent['commission_percent'] ?? 0).toString());
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('SET TOP-UP AGENT COMMISSION'),
          content: TextField(controller: controller, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Commission percentage', suffixText: '%')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () {
              final value = double.tryParse(controller.text.trim());
              if (value == null || value < 0 || value > 100) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a percentage from 0 to 100.')));
                return;
              }
              Navigator.pop(ctx, true);
            }, child: const Text('SAVE')),
          ],
        ),
      );
      if (confirmed != true) return;
      await Backend.client.rpc('owner_set_topup_agent_commission', params: {
        'p_member_id': agent['member_id'],
        'p_commission_percent': double.parse(controller.text.trim()),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Agent commission updated.')));
        await _loadRecords();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Commission update failed: $e')));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _reviewTopupAgentCreditRequests() async {
    try {
      final raw = await Backend.client.rpc('owner_list_topup_agent_credit_requests');
      var rows = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('TOP-UP AGENT CREDIT REQUESTS'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: rows.isEmpty
                  ? const Center(child: Text('No agent credit requests yet.'))
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) {
                        final row = rows[i];
                        final pending = row['status'] == 'pending';
                        return Card(child: ListTile(
                          title: Text('${row['agent_name'] ?? 'Agent'} • ZOONL ID ${row['agent_zoonl_id'] ?? '—'}'),
                          subtitle: Text('Agency: ${row['agency_name'] ?? '—'}\nRequested: ${row['requested_coins'] ?? 0} coins • Earned commission: \$ ${row['commission_earned_usd'] ?? 0}\nStatus: ${(row['status'] ?? '').toString().toUpperCase()}'),
                          isThreeLine: true,
                          trailing: pending ? PopupMenuButton<String>(
                            onSelected: (decision) async {
                              final note = TextEditingController();
                              try {
                                if (decision == 'rejected') {
                                  final value = await showDialog<String>(context: ctx, builder: (dctx) => AlertDialog(
                                    title: const Text('Reject credit request'),
                                    content: TextField(controller: note, decoration: const InputDecoration(labelText: 'Reason (optional)')),
                                    actions: [TextButton(onPressed: () => Navigator.pop(dctx), child: const Text('CANCEL')), FilledButton(onPressed: () => Navigator.pop(dctx, note.text.trim()), child: const Text('REJECT'))],
                                  ));
                                  if (value == null) return;
                                }
                                final reviewRaw = await Backend.client.rpc('owner_review_topup_agent_credit_request', params: {
                                  'p_request_id': row['id'],
                                  'p_decision': decision,
                                  'p_review_note': note.text.trim(),
                                });
                                final reviewResult = reviewRaw is Map ? Map<String, dynamic>.from(reviewRaw) : <String, dynamic>{};
                                if (decision == 'approved' && reviewResult['success'] == true && mounted) {
                                  await showZoonlTopupConfirmation(context,
                                    title: 'Agent credit request approved and stock added',
                                    transactionNo: (row['id'] ?? '').toString(),
                                    recipientName: (row['agent_name'] ?? 'Top-up Agent').toString(),
                                    recipientId: (row['agent_zoonl_id'] ?? '—').toString(),
                                    agencyName: (row['agency_name'] ?? 'Agency').toString(),
                                    coins: (reviewResult['requested_coins'] ?? row['requested_coins'] ?? 0).toString(),
                                    source: 'Owner',
                                    balance: (reviewResult['new_stock'] ?? 'Updated').toString(),
                                  );
                                }
                                final refreshed = await Backend.client.rpc('owner_list_topup_agent_credit_requests');
                                rows = refreshed is List ? refreshed.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
                                setDialogState(() {});
                                await _loadRecords();
                              } catch (e) {
                                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Request review failed: $e')));
                              } finally {
                                note.dispose();
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'approved', child: Text('Approve and allocate')),
                              PopupMenuItem(value: 'rejected', child: Text('Reject')),
                            ],
                          ) : Text((row['status'] ?? '').toString().toUpperCase()),
                        ));
                      },
                    ),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE'))],
          ),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load credit requests: $e')));
    }
  }

  Future<void> _showTopupStockAllocationHistory() async {
    try {
      final raw = await Backend.client.rpc('get_my_topup_stock_allocation_history', params: {'p_limit': 200});
      final rows = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('AGENCY STOCK ALLOCATION HISTORY'),
          content: SizedBox(width: 540, height: 460,
            child: rows.isEmpty
              ? const Center(child: Text('No stock allocations recorded yet.'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final row = rows[i];
                    return Card(
                      color: _panel,
                      child: ListTile(
                        title: Text('${row['agency_name'] ?? 'Agency'} • ${row['agent_name'] ?? 'Agent'}'),
                        subtitle: Text('Agent ID: #${row['official_topup_id'] ?? '—'} • ZOONL ID: ${row['agent_zoonl_id'] ?? '—'}\nAdded: ${row['coins_added'] ?? 0} Coins • New stock: ${row['balance_after'] ?? 0} • ${row['actor_role'] ?? 'Owner'}'),
                        isThreeLine: true,
                        trailing: IconButton(
                          tooltip: 'Open / save PDF receipt',
                          icon: const Icon(Icons.picture_as_pdf, color: _gold),
                          onPressed: () async {
                            await showZoonlTopupConfirmation(context,
                              title: 'Historical agency stock allocation',
                              transactionNo: (row['id'] ?? '').toString(),
                              recipientName: (row['agent_name'] ?? 'Agent').toString(),
                              recipientId: (row['agent_zoonl_id'] ?? '—').toString(),
                              agencyName: (row['agency_name'] ?? 'Agency').toString(),
                              coins: (row['coins_added'] ?? 0).toString(),
                              source: (row['actor_role'] ?? 'Owner').toString(),
                              balance: (row['balance_after'] ?? 0).toString(),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CLOSE'))],
        ),
      );
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Stock allocation history could not load: $error')),
      );
    }
  }

  Future<void> _setTopupAgencyWhatsapp(Map<String,dynamic> agent) async {
    final controller = TextEditingController();
    try {
      final row = await Backend.client.from('agencies')
          .select('official_whatsapp_number')
          .eq('id', agent['agency_id'])
          .maybeSingle();
      controller.text = (row?['official_whatsapp_number'] ?? '').toString();
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFFF8F3FC),
          title: Text('Official WhatsApp • ' + (agent['agency_name'] ?? 'Agency').toString()),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'WhatsApp number with country code', hintText: '+971...'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('SAVE')),
          ],
        ),
      );
      if (confirmed != true) return;
      await Backend.client.rpc('owner_set_agency_official_whatsapp', params: {
        'p_agency_id': agent['agency_id'],
        'p_number': controller.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Official agency WhatsApp saved.')));
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('WhatsApp contact could not be saved: $error')));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _showTopupAgentHistory(Map<String,dynamic> agent) async {
    try {
      final raw=await Backend.client.rpc('owner_list_topup_agent_transactions',params:{
        'p_member_id':agent['member_id'],'p_limit':200,
      });
      final rows=raw is List?raw.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList():<Map<String,dynamic>>[];
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
        backgroundColor:const Color(0xFFF8F3FC),
        title:Text('Top-up History • Agent #${agent['official_topup_id']}',style:const TextStyle(color:Color(0xFF5A3B7B),fontWeight:FontWeight.w900)),
        content:SizedBox(width:520,height:460,child:rows.isEmpty?const Center(child:Text('No top-up transactions recorded yet.')):
          ListView.separated(itemCount:rows.length,separatorBuilder:(_,__)=>const Divider(height:1),itemBuilder:(_,i){
            final row=rows[i];final dt=DateTime.tryParse((row['created_at']??'').toString())?.toLocal();
            return ListTile(leading:const Icon(Icons.receipt_long,color:Color(0xFF8C64B4)),
              title:Text('${row['coins']??0} coins • ${row['receiver_name']??'User'}'),
              subtitle:Text('To ZOONL ID ${row['receiver_zoonl_id']??'N/A'} • ${dt??''}'));
          })),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('CLOSE'))],
      ));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Top-up history could not load: $e')));}
  }

  Future<void> _showUserFinancialDetail(Map<String, dynamic> userRow) async {
    final zoonlId = (userRow['zoonl_id'] ?? '').toString();
    if (zoonlId.isEmpty) return;
    try {
      final raw = await Backend.client.rpc(
        'get_owner_user_financial_detail',
        params: {'p_zoonl_id': zoonlId},
      );
      final detail = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      final user = detail['user'] is Map ? Map<String, dynamic>.from(detail['user']) : <String, dynamic>{};
      final wallet = detail['wallet'] is Map ? Map<String, dynamic>.from(detail['wallet']) : <String, dynamic>{};
      final transactions = detail['transactions'] is List
          ? (detail['transactions'] as List).whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: Text('${user['display_name'] ?? 'ZOONL User'} • #$zoonlId',
              style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
          content: SizedBox(
            width: 560,
            height: 560,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                Chip(label: Text('Coins: ${wallet['coins'] ?? 0}')),
                Chip(label: Text('Diamonds: ${wallet['diamonds'] ?? 0}')),
                Chip(label: Text(user['is_restricted'] == true ? 'RESTRICTED' : 'ACTIVE')),
              ]),
              Text('Country: ${user['country'] ?? '—'} • Created: ${(user['created_at'] ?? '—').toString().split('T').first}',
                  style: const TextStyle(color: _muted, fontSize: 11)),
              const Divider(),
              const Text('WALLET TRANSACTION HISTORY',
                  style: TextStyle(color: _gold, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Expanded(
                child: transactions.isEmpty
                    ? const Center(child: Text('No wallet transactions recorded.', style: TextStyle(color: _muted)))
                    : ListView.separated(
                        itemCount: transactions.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, index) {
                          final tx = transactions[index];
                          final date = DateTime.tryParse((tx['created_at'] ?? '').toString())?.toLocal();
                          final agency = (tx['agency_name'] ?? '').toString();
                          final agent = (tx['agent_zoonl_id'] ?? '').toString();
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${tx['transaction_type'] ?? 'Transaction'} • ${tx['amount'] ?? 0} ${tx['currency'] ?? ''}',
                                style: const TextStyle(color: _portalText, fontWeight: FontWeight.w800, fontSize: 12)),
                            subtitle: Text([
                              (tx['description'] ?? '').toString(),
                              if (agency.isNotEmpty) 'Agency: $agency',
                              if (agent.isNotEmpty) 'Agent ZOONL ID: $agent',
                              if (tx['official_topup_id'] != null) 'Agent number: #${tx['official_topup_id']}',
                              date?.toString() ?? '',
                            ].where((value) => value.isNotEmpty).join(' • '),
                                style: const TextStyle(color: _muted, fontSize: 10)),
                          );
                        },
                      ),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CLOSE'))],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('User wallet detail could not load: $error')),
        );
      }
    }
  }

  Future<void> _openAgencyStatement(Map<String, dynamic> row) async {
    final path = (row['storage_path'] ?? '').toString();
    final fileName = (row['file_name'] ?? 'ZOONL_Agency_Statement.pdf').toString();
    if (path.isEmpty) return;
    try {
      final bytes = await Backend.client.storage
          .from('agency-documents-private')
          .download(path);
      await Printing.layoutPdf(
        name: fileName,
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Agency statement could not be opened: $error')),
        );
      }
    }
  }

  Future<void> _loadRecords() async {
    if (selected == 0 || selected == 14 || selected == 15 || selected == 17) {
      setState(() { loading = false; error = null; records = []; });
      return;
    }
    setState(() { loading = true; error = null; });
    try {
      final List<Map<String, dynamic>> rows;
      if (selected == 3) {
        final raw = await Backend.client.rpc('get_owner_user_directory');
        rows = raw is List
            ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      } else if (selected == 4) {
        final raw = await Backend.client.rpc('get_owner_wallet_directory');
        rows = raw is List
            ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      } else if (selected == 1) {
        final raw = await Backend.client.rpc('get_owner_admin_directory');
        rows = raw is List
            ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      } else if (selected == 19) {
        rows = (await Backend.client
            .from('user_reports')
            .select('*')
            .order('created_at', ascending: false)
            .limit(100))
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      } else if (selected == 20) {
        rows = (await Backend.client
            .from('agency_monthly_statements')
            .select('id,agency_id,agency_owner_id,month_start,storage_path,file_name,totals,uploaded_at,agencies(agency_name,agency_code)')
            .order('month_start', ascending: false)
            .limit(200))
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      } else if (selected == 5) {
        final raw = await Backend.client.rpc('owner_list_direct_topup_history', params: {'p_limit': 300});
        rows = raw is List
            ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      } else if (selected == 18) {
        final raw = await Backend.client.rpc('owner_list_topup_agents');
        rows = raw is List
            ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      } else if (selected == 16) {
        rows = (await Backend.client
            .from('host_applications')
            .select('id,user_id,application_status,registration_source,agency_id,agency_code,created_at,review_note')
            .order('created_at', ascending: false)
            .limit(100))
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      } else {
        rows = await Backend.fetchPortalRows(_table);
      }
      if (!mounted) return;
      setState(() { records = rows; loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { error = e.toString(); loading = false; records = []; });
    }
  }

  void _select(int index) {
    setState(() { selected = index; });
    _loadRecords();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _portalHeader('OWNER MASTER CONTROL', 'OFFICIAL OWNER • ZOONL ID 10001', Icons.workspace_premium),
      SizedBox(
        height: 58,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          itemCount: sections.length,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: ChoiceChip(
              label: Text(sections[i].title),
              selected: selected == i,
              onSelected: (_) => _select(i),
              selectedColor: _gold.withOpacity(.22),
              backgroundColor: _panel,
              labelStyle: TextStyle(color: selected == i ? _portalText : _muted, fontSize: 11, fontWeight: FontWeight.w700),
              side: BorderSide(color: selected == i ? _gold : _portalBorder),
            ),
          ),
        ),
      ),
      Expanded(child: _ownerSectionContent()),
    ]);
  }

  Widget _ownerSectionContent() {
    if (selected == 0) return _overview();
    if (selected == 2) return const OwnerAgencyReviewScreen();
    if (selected == 14) {
      return const ZoonlCosmeticCatalogScreen(
        bagOnly: false,
        ownerManagement: true,
      );
    }
    if (selected == 15) return const SvipOwnerControlScreen();
    if (selected == 17) return const OwnerEarningSettingsScreen();
    return _records();
  }

  Widget _overview() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _portalCard('PLATFORM AUTHORITY', 'Owner authority is verified through the Supabase is_zoonl_owner() function. Public ID alone never grants access.', Icons.verified_user),
      const SizedBox(height: 12),
      _portalGrid([
        ('Admin Registry', 'Permission rows', Icons.admin_panel_settings),
        ('Agency Registry', 'Applications', Icons.business),
        ('User Directory', 'Profiles', Icons.people),
        ('Wallet Accounts', 'Wallet records', Icons.account_balance_wallet),
        ('Top-up & Transactions', 'Ledger records', Icons.receipt_long),
        ('Gift Catalogue', 'Gift records', Icons.card_giftcard),
        ('Live Operations', 'Room records', Icons.live_tv),
        ('Security & Audit', 'Administrative history', Icons.security),
        ('Owner Settings', 'Platform settings', Icons.settings),
        ('Manual Top-up Requests', 'Approve or reject receipts', Icons.payments),
        ('Payment Channels', 'Payment destinations', Icons.account_balance),
        ('Withdrawal Requests', 'Payout records', Icons.request_quote),
        ('SVIP Membership', 'Price, duration and top-up rewards', Icons.diamond),
        ('Host Verification', 'Review adult ID submissions', Icons.verified_user),
      ]),
      const SizedBox(height: 14),
      _portalCard('OWNER-ONLY OPERATIONS', 'Admin permissions, official role issuance, coin adjustments, agency approvals and payout decisions must be completed by trusted server functions. The portal reads protected records and never fabricates balances or approvals.', Icons.lock),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: () => _select(1),
        icon: const Icon(Icons.admin_panel_settings),
        label: const Text('OPEN ADMIN REGISTRY'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(2),
        icon: const Icon(Icons.business),
        label: const Text('OPEN AGENCY REGISTRY'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(16),
        icon: const Icon(Icons.how_to_reg),
        label: const Text('OPEN HOST APPLICATIONS'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(5),
        icon: const Icon(Icons.account_balance_wallet),
        label: const Text('OPEN WALLET & TOP-UP RECORDS'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(17),
        icon: const Icon(Icons.monetization_on_outlined),
        label: const Text('OPEN EARNING RULES & SALARY SETTINGS'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(20),
        icon: const Icon(Icons.archive_outlined),
        label: const Text('OPEN AGENCY MONTHLY STATEMENTS'),
      ),
    ],
  );

  Widget _portalGrid(List<(String, String, IconData)> items) => GridView.count(
    crossAxisCount: 2,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 9,
    crossAxisSpacing: 9,
    childAspectRatio: 1.65,
    children: [
      for (int i = 0; i < items.length; i++)
        InkWell(
          onTap: () => _select(i + 1),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _portalBorder)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(items[i].$3, color: _gold, size: 23),
              const SizedBox(height: 7),
              Text(items[i].$1, style: const TextStyle(color: _portalText, fontWeight: FontWeight.w700, fontSize: 12)),
              Text(items[i].$2, style: const TextStyle(color: _muted, fontSize: 10)),
            ]),
          ),
        ),
    ],
  );

  Widget _records() {
    final filtered = records.where((row) => row.toString().toLowerCase().contains(search.text.toLowerCase())).toList();
    return Column(children: [
      if (selected == 5)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: loading ? null : _ownerTopupUserWallet,
              icon: const Icon(Icons.account_balance_wallet_outlined),
              label: const Text('DIRECT USER WALLET TOP-UP'),
            ),
          ),
        ),
      if (selected == 18)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: loading ? null : _assignTopupAgent, icon: const Icon(Icons.person_add_alt_1), label: const Text('ASSIGN AGENT')),
            OutlinedButton.icon(onPressed: loading ? null : _reviewTopupAgentCreditRequests, icon: const Icon(Icons.request_quote_outlined), label: const Text('CREDIT REQUESTS')),
            OutlinedButton.icon(onPressed: loading ? null : _showTopupStockAllocationHistory, icon: const Icon(Icons.receipt_long_outlined), label: const Text('STOCK HISTORY / PDF')),
          ]),
        ),
      if (selected == 11)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: FilledButton.icon(
            onPressed: loading ? null : () => _editTopupChannel(),
            icon: const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 24),
            label: const Text('ADD PAYMENT CHANNEL'),
          ),
        ),
      if (selected == 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: FilledButton.icon(
            onPressed: _manageOfficialAdmin,
            icon: const Icon(Icons.admin_panel_settings),
            label: const Text('CREATE / UPDATE / REVOKE OFFICIAL ADMIN'),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: TextField(
          controller: search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search records'),
        ),
      ),
      if (loading) const LinearProgressIndicator(color: _gold),
      if (error != null) Padding(padding: const EdgeInsets.all(16), child: Text('Could not load $_table: $error', style: const TextStyle(color: Color(0xFFE47777)))),
      Expanded(
        child: filtered.isEmpty && !loading && error == null
            ? const Center(child: Text('No records returned by the connected database.', style: TextStyle(color: _muted)))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final row = filtered[i];
                  final title = selected == 5
                      ? '${row['display_name'] ?? 'ZOONL User'} • ${row['amount'] ?? 0} Coins'
                      : selected == 10
                      ? 'Manual Top-up • ${row['amount_usd'] ?? 0} USD'
                      : selected == 12
                      ? 'Withdrawal • ${row['amount'] ?? 0} ${row['currency'] ?? ''}'
                      : selected == 20
                      ? '${(row['agencies'] is Map ? row['agencies']['agency_name'] : 'Agency')} • ${(row['month_start'] ?? '').toString().substring(0, 7)}'
                      : selected == 18 || selected == 1 || selected == 3 || selected == 4
                      ? (row['display_name'] ?? row['zoonl_id'] ?? 'ZOONL User')
                      : selected == 19
                          ? '${row['report_type'] ?? 'User report'} • ${row['status'] ?? 'pending'}'
                          : row['display_name'] ?? row['agency_name'] ?? row['name'] ?? row['id'] ?? 'Database record';
                  final statementTotals = row['totals'] is Map
                      ? Map<String, dynamic>.from(row['totals'])
                      : <String, dynamic>{};
                  final rowSubtitle = selected == 5
                      ? 'ZOONL ID: ${row['zoonl_id'] ?? '—'} • ${row['transaction_type'] ?? 'top-up'} • ${row['created_at'] ?? ''}\n${row['description'] ?? ''}'
                      : selected == 20
                      ? 'Agency ID: ${row['agencies'] is Map ? row['agencies']['agency_code'] ?? '—' : '—'} • Gross: ${statementTotals['gross_diamonds'] ?? 0} • Agency: ${statementTotals['agency_commission_diamonds'] ?? 0} • Host: ${statementTotals['host_earning_diamonds'] ?? 0} Diamonds'
                      : selected == 18
                      ? 'Official Top-up ID: ${row['official_topup_id']} • ZOONL ID: ${row['zoonl_id']} • Stock: ${row['topup_balance_coins']} coins • Commission: ${row['commission_percent'] ?? 0}% • Earned: \$ ${row['commission_earned_usd'] ?? 0} • PIN: ${row['pin_is_set'] == true ? 'SET' : 'NOT SET'} • ${row['agency_name']}'
                      : selected == 1
                          ? 'Admin ID: ${row['official_admin_id'] ?? 'Not assigned'} • ZOONL ID: ${row['zoonl_id'] ?? 'N/A'} • ${row['admin_role'] ?? 'Admin'} • ${row['is_active'] == true ? 'ACTIVE' : 'REVOKED'}'
                          : selected == 4
                              ? 'ZOONL ID: ${row['zoonl_id'] ?? 'N/A'} • Coins: ${row['coins'] ?? 0} • Diamonds: ${row['diamonds'] ?? 0} • ${row['country'] ?? ''}'
                      : selected == 3
                              ? 'ZOONL ID: ${row['zoonl_id'] ?? 'N/A'} • ${row['country'] ?? ''} • ${row['is_blocked'] == true ? 'PERMANENTLY RESTRICTED' : 'ACTIVE'}${(row['block_reason'] ?? '').toString().isEmpty ? '' : ' • Reason: ${row['block_reason']}'}'
                              : selected == 19
                                  ? 'Reported user: ${row['reported_user_id'] ?? 'N/A'} • Reporter: ${row['reporter_id'] ?? 'N/A'} • ${row['description'] ?? ''}'
                                  : selected == 12
                                      ? 'Status: ${(row['request_status'] ?? 'pending').toString().toUpperCase()} • Payout: ${row['payout_method'] ?? '—'} • 24h due: ${row['processing_due_at'] ?? 'Not recorded'}'
                                      : selected == 10
                                          ? 'Status: ${(row['request_status'] ?? 'pending').toString().toUpperCase()} • Base: ${row['base_coins'] ?? row['coins'] ?? 0} • Bonus: ${row['bonus_percent'] ?? 0}% (+${row['bonus_coins'] ?? 0}) • Total: ${row['coins'] ?? 0} Coins • Ref: ${row['payment_reference'] ?? '—'}'
                                          : row.entries.take(5).map((e) => '${e.key}: ${e.value}').join(' • ');
                  return Card(
                    color: _panel,
                    child: ListTile(
                      leading: Icon(
                        selected == 1 ? Icons.admin_panel_settings_rounded : Icons.storage_outlined,
                        color: _gold,
                      ),
                      title: Text(title.toString(), style: const TextStyle(color: _portalText, fontWeight: FontWeight.w700)),
                      subtitle: Text(rowSubtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 10)),
                      trailing: selected == 5
                          ? IconButton(
                              tooltip: 'Open / save official PDF receipt',
                              icon: const Icon(Icons.picture_as_pdf, color: _gold),
                              onPressed: () => showZoonlTopupConfirmation(context,
                                title: 'Historical user wallet top-up',
                                transactionNo: (row['id'] ?? '').toString(),
                                recipientName: (row['display_name'] ?? 'ZOONL User').toString(),
                                recipientId: (row['zoonl_id'] ?? '—').toString(),
                                coins: (row['amount'] ?? 0).toString(),
                                source: (row['transaction_type'] ?? 'Owner/Admin').toString(),
                                balance: 'Recorded in wallet ledger',
                              ),
                            )
                          : selected == 20
                          ? IconButton(
                              tooltip: 'Open / save PDF statement',
                              icon: const Icon(Icons.download_rounded, color: _gold),
                              onPressed: () => _openAgencyStatement(row),
                            )
                          : selected == 3
                          ? PopupMenuButton<String>(
                              onSelected: (action) => _setUserRestriction(row, action == 'block'),
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: row['is_blocked'] == true ? 'unblock' : 'block',
                                  child: Text(row['is_blocked'] == true ? 'Lift permanent block' : 'Permanently block user'),
                                ),
                              ],
                            )
                          : selected == 19 && (row['status'] ?? 'pending') == 'pending'
                          ? PopupMenuButton<String>(
                              onSelected: (status) => _reviewUserReport(row, status),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'reviewed', child: Text('Mark Reviewed')),
                                PopupMenuItem(value: 'resolved', child: Text('Resolve Report')),
                                PopupMenuItem(value: 'rejected', child: Text('Reject Report')),
                              ],
                            )
                          : selected == 18
                          ? PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'allocate') _allocateTopupStock(row);
                                if (action == 'history') _showTopupAgentHistory(row);
                                if (action == 'whatsapp') _setTopupAgencyWhatsapp(row);
                                if (action == 'commission') _setTopupAgentCommission(row);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'allocate', child: Text('Allocate coins')),
                                PopupMenuItem(value: 'history', child: Text('View top-up history')),
                                PopupMenuItem(value: 'whatsapp', child: Text('Set official WhatsApp')),
                                PopupMenuItem(value: 'commission', child: Text('Set agent commission %')),
                              ],
                            )
                          : selected == 11
                           ? PopupMenuButton<String>(
                               onSelected: (action) {
                                 if (action == 'edit') _editTopupChannel(row);
                                 if (action == 'toggle') _toggleTopupChannel(row);
                               },
                               itemBuilder: (_) => [
                                 const PopupMenuItem(value: 'edit', child: Text('Edit channel')),
                                 PopupMenuItem(
                                   value: 'toggle',
                                   child: Text(row['is_active'] == true ? 'Disable channel' : 'Enable channel'),
                                 ),
                               ],
                             )
                           : selected == 6
                          ? IconButton(
                              tooltip: 'Edit gift coin price',
                              icon: const Icon(Icons.edit, color: _gold),
                              onPressed: () => _editGiftPrice(row),
                            )
                          : selected == 12 && ['pending', 'under_review', 'approved'].contains((row['request_status'] ?? '').toString())
                              ? PopupMenuButton<String>(
                                  onSelected: (decision) => _reviewWithdrawal(row, decision),
                                  itemBuilder: (_) => [
                                    if (row['request_status'] == 'pending')
                                      const PopupMenuItem(value: 'under_review', child: Text('Move to Under Review')),
                                    if (row['request_status'] == 'pending' || row['request_status'] == 'under_review')
                                      const PopupMenuItem(value: 'approved', child: Text('Approve')),
                                    if (row['request_status'] == 'pending' || row['request_status'] == 'under_review' || row['request_status'] == 'approved')
                                      const PopupMenuItem(value: 'rejected', child: Text('Reject and Refund')),
                                    if (row['request_status'] == 'approved')
                                      const PopupMenuItem(value: 'paid', child: Text('Mark Paid with Reference')),
                                  ],
                                )
                          : selected == 13 || (selected == 10 && (row['request_status'] ?? '') == 'pending') ||
                                  (selected == 16 && (row['application_status'] ?? '') == 'pending')
                              ? PopupMenuButton<String>(
                                  onSelected: (decision) {
                                    if (selected == 10 && decision == 'preview') {
                                      _previewManualTopupReceipt(row);
                                    } else if (selected == 10) {
                                      _reviewManualTopup(row, decision);
                                    } else if (selected == 13 && decision == 'preview') {
                                      _previewHostVerification(row);
                                    } else if (selected == 13) {
                                      _reviewHostVerification(row, decision);
                                    } else {
                                      _reviewHostApplication(row, decision);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    if (selected == 10)
                                      const PopupMenuItem(value: 'preview', child: Text('Preview payment slip')),
                                    if (selected == 13)
                                      const PopupMenuItem(value: 'preview', child: Text('Preview private ID files')),
                                    if (selected != 13 || (row['verification_status'] ?? '') == 'pending')
                                      const PopupMenuItem(value: 'approved', child: Text('Approve')),
                                    if (selected != 13 || (row['verification_status'] ?? '') == 'pending')
                                      const PopupMenuItem(value: 'rejected', child: Text('Reject')),
                                  ],
                                )
                              : const Icon(Icons.chevron_right, color: _gold),
                      onTap: selected == 3 || selected == 4
                          ? () => _showUserFinancialDetail(row)
                          : selected == 20 || selected == 18 || selected == 6 || selected == 11 || selected == 13 ||
                              (selected == 19 && (row['status'] ?? 'pending') == 'pending') ||
                              (selected == 10 && (row['request_status'] ?? '') == 'pending') ||
                              (selected == 12 && ['pending', 'under_review', 'approved'].contains((row['request_status'] ?? '').toString())) ||
                              (selected == 16 && (row['application_status'] ?? '') == 'pending')
                          ? null
                          : () => showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: _panel,
                          title: Text(title.toString(), style: const TextStyle(color: _gold)),
                          content: SingleChildScrollView(child: Text(row.entries.map((e) => '${e.key}: ${e.value}').join('\n'), style: const TextStyle(color: _muted, fontSize: 12))),
                          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE'))],
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: OutlinedButton.icon(onPressed: loading ? null : _loadRecords, icon: const Icon(Icons.refresh), label: const Text('REFRESH DATABASE RECORDS')),
      ),
    ]);
  }
}

class AdminOperationsPortalScreen extends StatelessWidget {
  final Map<String, bool> permissions;
  const AdminOperationsPortalScreen({super.key, required this.permissions});

  @override
  Widget build(BuildContext context) {
    final granted = permissions.entries.where((e) => e.value).toList();
    return Column(children: [
      _portalHeader('ADMIN OPERATIONS PORTAL', 'ONLY OWNER-GRANTED PERMISSIONS', Icons.admin_panel_settings),
      Expanded(child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _portalCard('YOUR ACCESS SCOPE', 'Only permissions confirmed by is_zoonl_admin_allowed() are shown. Missing permissions remain unavailable.', Icons.verified_user),
          const SizedBox(height: 12),
          for (final item in granted)
            Card(
              color: _panel,
              child: ListTile(
                leading: const Icon(Icons.check_circle_outline, color: _teal),
                title: Text(item.key.replaceAll('_', ' ').toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                subtitle: const Text('Permission verified by Supabase', style: TextStyle(color: _muted, fontSize: 11)),
                trailing: const Icon(Icons.lock_open, color: _teal),
              ),
            ),
          AdminActionsPanel(permissions: permissions),
          const SizedBox(height: 12),
          _portalCard('SECURITY RULE', 'Admin cannot grant permissions, issue Owner identity, change owner settings or exceed the limits granted by the Owner.', Icons.shield),
        ],
      )),
    ]);
  }
}

class AgencyPortalScreen extends StatefulWidget {
  const AgencyPortalScreen({super.key});
  @override
  State<AgencyPortalScreen> createState() => _AgencyPortalScreenState();
}

class _AgencyPortalScreenState extends State<AgencyPortalScreen> {
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> rows = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      final result = await Backend.fetchPortalRows('agency_applications');
      if (!mounted) return;
      setState(() { rows = result; loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { error = e.toString(); loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    appBar: AppBar(title: const Text('Agency & Creator Portal')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      _portalHeader('OFFICIAL AGENCY CENTER', 'STREAMER • TOP-UP • COMBINED AGENCY', Icons.business_center),
      const SizedBox(height: 14),
      _portalCard('AGENCY APPLICATIONS', 'Application records below are loaded from the connected agency_applications table. Approval and official agency ID issuance remain Owner-authorized server operations.', Icons.assignment),
      const SizedBox(height: 10),
      FilledButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HostVerificationScreen())), icon: const Icon(Icons.verified_user), label: const Text('HOST ID VERIFICATION (18+)')),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const OfficialAgencyPortalScreen())), icon: const Icon(Icons.add_business), label: const Text('START OFFICIAL AGENCY REQUEST')),
      const SizedBox(height: 14),
      if (loading) const Center(child: CircularProgressIndicator(color: _gold)),
      if (error != null) Text('Agency records could not be loaded: $error', style: const TextStyle(color: Color(0xFFE47777))),
      if (!loading && error == null && rows.isEmpty)
        const Padding(padding: EdgeInsets.all(20), child: Text('No agency application records returned.', textAlign: TextAlign.center, style: TextStyle(color: _muted))),
      for (final row in rows)
        Card(color: _panel, child: ListTile(
          leading: const Icon(Icons.business, color: _gold),
          title: Text((row['agency_name'] ?? row['name'] ?? row['id'] ?? 'Agency application').toString(), style: const TextStyle(color: _portalText)),
          subtitle: Text(row.entries.take(4).map((e) => '${e.key}: ${e.value}').join(' • '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 10)),
        )),
      OutlinedButton.icon(onPressed: loading ? null : _load, icon: const Icon(Icons.refresh), label: const Text('REFRESH')),
    ]),
  );

  Future<void> _submitHostVerification() async {
    final legalName = TextEditingController();
    final country = TextEditingController();
    final dob = TextEditingController();
    XFile? front;
    XFile? back;
    XFile? selfie;

    Future<void> pickDate(StateSetter setDialogState) async {
      final now = DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: DateTime(now.year - 18, now.month, now.day),
        firstDate: DateTime(1900),
        lastDate: now,
        helpText: 'SELECT DATE OF BIRTH',
      );
      if (picked == null) return;
      setDialogState(() {
        dob.text =
            '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}-'
            '${picked.day.toString().padLeft(2, '0')}';
      });
    }

    final values = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('Host identity verification (18+)'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: legalName, decoration: const InputDecoration(labelText: 'Legal name')),
                  TextField(controller: country, decoration: const InputDecoration(labelText: 'Country')),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Date of birth'),
                    subtitle: Text(dob.text.isEmpty ? 'Select date' : dob.text),
                    trailing: const Icon(Icons.calendar_month),
                    onTap: () => pickDate(setDialogState),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (file != null) setDialogState(() => front = file);
                    },
                    icon: const Icon(Icons.credit_card),
                    label: Text(front == null ? 'ID FRONT' : 'FRONT: ${front!.name}'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (file != null) setDialogState(() => back = file);
                    },
                    icon: const Icon(Icons.credit_card),
                    label: Text(back == null ? 'ID BACK' : 'BACK: ${back!.name}'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (file != null) setDialogState(() => selfie = file);
                    },
                    icon: const Icon(Icons.person_pin),
                    label: Text(selfie == null ? 'SELFIE WITH ID' : 'SELFIE: ${selfie!.name}'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Verification is restricted to adults aged 18 or older. Documents are uploaded to private storage.',
                    style: TextStyle(color: _muted, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(
              onPressed: () {
                final birthDate = DateTime.tryParse(dob.text);
                final now = DateTime.now();
                final adultCutoff = DateTime(now.year - 18, now.month, now.day);
                if (legalName.text.trim().length < 3 ||
                    country.text.trim().isEmpty ||
                    birthDate == null ||
                    birthDate.isAfter(adultCutoff) ||
                    front == null ||
                    back == null ||
                    selfie == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Adults only. Complete legal name, date, country and all three ID images.')),
                  );
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('SUBMIT FOR REVIEW'),
            ),
          ],
        ),
      ),
    );

    try {
      if (values != true || front == null || back == null || selfie == null) return;
      final user = Backend.currentUser;
      if (user == null) throw StateError('Login required.');
      Future<String> upload(XFile file, String label) async {
        final extension = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : 'jpg';
        final path = '${user.id}/${label}_${DateTime.now().microsecondsSinceEpoch}.$extension';
        await Backend.client.storage.from('host-kyc-private').uploadBinary(
          path,
          await file.readAsBytes(),
          fileOptions: FileOptions(contentType: file.mimeType ?? 'image/jpeg', upsert: false),
        );
        return path;
      }

      final frontPath = await upload(front!, 'id_front');
      final backPath = await upload(back!, 'id_back');
      final selfiePath = await upload(selfie!, 'selfie_with_id');
      await Backend.client.rpc(
        'submit_host_verification',
        params: {
          'p_legal_name': legalName.text.trim(),
          'p_date_of_birth': dob.text,
          'p_country': country.text.trim(),
          'p_id_front_path': frontPath,
          'p_id_back_path': backPath,
          'p_selfie_with_id_path': selfiePath,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Host verification submitted for Owner review.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Host verification failed: $error')),
        );
      }
    } finally {
      legalName.dispose();
      country.dispose();
      dob.dispose();
    }
  }

  Future<void> _agencyApplicationInfo(BuildContext context) async {
    final name = TextEditingController();
    final country = TextEditingController();
    final phone = TextEditingController();
    final whatsapp = TextEditingController();
    final depositReference = TextEditingController();
    XFile? receipt;
    var agencyType = 'streamer';

    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('Agency application', style: TextStyle(color: _gold)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Agency name')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: agencyType,
                    decoration: const InputDecoration(labelText: 'Agency type'),
                    items: const [
                      DropdownMenuItem(value: 'streamer', child: Text('Streamer Agency')),
                      DropdownMenuItem(value: 'topup', child: Text('Top-up Agency')),
                      DropdownMenuItem(value: 'both', child: Text('Both')),
                    ],
                    onChanged: (value) => setDialogState(() => agencyType = value ?? 'streamer'),
                  ),
                  TextField(controller: country, decoration: const InputDecoration(labelText: 'Country')),
                  TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Contact phone')),
                  TextField(controller: whatsapp, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp number')),
                  TextField(controller: depositReference, decoration: const InputDecoration(labelText: 'USD 300 deposit reference')),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (picked != null) setDialogState(() => receipt = picked);
                    },
                    icon: const Icon(Icons.receipt_long),
                    label: Text(receipt == null ? 'UPLOAD DEPOSIT RECEIPT' : receipt!.name),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty ||
                    country.text.trim().isEmpty ||
                    phone.text.trim().isEmpty ||
                    whatsapp.text.trim().isEmpty ||
                    depositReference.text.trim().isEmpty ||
                    receipt == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Complete all fields and attach the deposit receipt.')),
                  );
                  return;
                }
                Navigator.pop(dialogContext, {
                  'name': name.text.trim(),
                  'type': agencyType,
                  'country': country.text.trim(),
                  'phone': phone.text.trim(),
                  'whatsapp': whatsapp.text.trim(),
                  'reference': depositReference.text.trim(),
                  'receiptName': receipt!.name,
                });
              },
              child: const Text('SUBMIT APPLICATION'),
            ),
          ],
        ),
      ),
    );

    try {
      if (values == null || receipt == null) return;
      final user = Backend.currentUser;
      if (user == null) throw StateError('Login required.');
      final extension = receipt!.name.contains('.')
          ? receipt!.name.split('.').last.toLowerCase()
          : 'jpg';
      final path = '${user.id}/agency_deposit_${DateTime.now().microsecondsSinceEpoch}.$extension';
      final bytes = await receipt!.readAsBytes();
      await Backend.client.storage.from('agency-documents-private').uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(
          contentType: receipt!.mimeType ?? 'image/jpeg',
          upsert: false,
        ),
      );
      await Backend.client.rpc(
        'submit_agency_application',
        params: {
          'p_proposed_name': values['name'],
          'p_agency_type': values['type'],
          'p_contact_details': {
            'country': values['country'],
            'phone': values['phone'],
            'whatsapp': values['whatsapp'],
          },
          'p_deposit_reference': values['reference'],
          'p_deposit_receipt_path': path,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Agency application submitted for Owner review.')),
        );
        await _load();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Agency application failed: $error')),
        );
      }
    } finally {
      name.dispose();
      country.dispose();
      phone.dispose();
      whatsapp.dispose();
      depositReference.dispose();
    }
  }
}

class _PortalSection {
  final String title;
  final IconData icon;
  const _PortalSection(this.title, this.icon);
}

Widget _portalHeader(String title, String subtitle, IconData icon) => Container(
  margin: const EdgeInsets.fromLTRB(16, 14, 16, 8),
  padding: const EdgeInsets.all(17),
  decoration: BoxDecoration(
    gradient: const LinearGradient(colors: [Color(0xFFECE3F5), Color(0xFFF4DCE7), _bg]),
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: _gold.withOpacity(.55)),
  ),
  child: Row(children: [
    Container(width: 48, height: 48, decoration: BoxDecoration(color: _gold.withOpacity(.14), borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: _gold, size: 26)),
    const SizedBox(width: 13),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: _portalText, fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: .8)),
      const SizedBox(height: 4),
      Text(subtitle, style: const TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w700)),
    ])),
    const Icon(Icons.verified, color: _teal),
  ]),
);

Widget _portalCard(String title, String body, IconData icon) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(15),
  decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(15), border: Border.all(color: _portalBorder)),
  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: _gold, size: 24),
    const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: _portalText, fontSize: 12, fontWeight: FontWeight.w800)),
      const SizedBox(height: 5),
      Text(body, style: const TextStyle(color: _muted, fontSize: 11, height: 1.45)),
    ])),
  ]),
);
).hasMatch(id) || coins == null || coins <= 0) {
        throw ArgumentError('Enter a valid ZOONL ID and positive coin amount.');
      }
      final row = await Backend.client.from('user_public_profiles')
          .select('user_id,zoonl_id,display_name,username')
          .eq('zoonl_id', id).maybeSingle();
      if (row == null) throw StateError('No user found for ZOONL ID $id.');
      target = Map<String, dynamic>.from(row);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('CONFIRM OWNER TOP-UP'),
          content: Text('Recipient: ${target?['display_name'] ?? target?['username'] ?? 'ZOONL User'}\nZOONL ID: $id\nCoins: $coins\nOwner top-up has no daily or per-transaction limit.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('CONFIRM TOP-UP')),
          ],
        ),
      );
      if (confirmed != true) return;
      final receiptNo = 'ZNL-${DateTime.now().toUtc().millisecondsSinceEpoch}';
      final raw = await Backend.client.rpc('add_zoonl_coins', params: {
        'p_zoonl_id': id,
        'p_amount': coins,
        'p_description': 'ZOONL LIVE • Owner Direct Top-up • Ref: $receiptNo',
      });
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (result['success'] != true) throw StateError('The server did not confirm the wallet credit.');
      if (!mounted) return;
      await showZoonlTopupConfirmation(context,
        title: 'User wallet credited successfully',
        transactionNo: receiptNo,
        recipientName: (target?['display_name'] ?? target?['username'] ?? 'ZOONL User').toString(),
        recipientId: id,
        coins: coins.toString(),
        source: 'Owner',
        balance: (result['new_balance'] ?? 'Updated').toString(),
        rate: '1 USD = ${rate.toStringAsFixed(0)} Coins',
      );
      await _loadRecords();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Owner user top-up failed: $error')),
      );
    } finally {
      zoonlId.dispose();
      amount.dispose();
    }
  }

  Future<void> _assignTopupAgent() async {
    final zoonlId = TextEditingController();
    List<Map<String, dynamic>> agencies = [];
    try {
      final rows = await Backend.client.from('agencies')
          .select('id,agency_name,agency_code,agency_type')
          .eq('agency_status', 'approved')
          .inFilter('agency_type', ['topup', 'both'])
          .order('agency_name');
      agencies = List<Map<String, dynamic>>.from(rows);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Top-up agencies could not load: $error')));
      zoonlId.dispose();
      return;
    }
    if (agencies.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No approved Top-up or Combined agency is available.')));
      zoonlId.dispose();
      return;
    }
    var agencyId = agencies.first['id'].toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('Assign Official Top-up Agent'),
          content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: agencyId, isExpanded: true,
              decoration: const InputDecoration(labelText: 'Approved agency'),
              items: agencies.map((agency) => DropdownMenuItem(
                value: agency['id'].toString(),
                child: Text('${agency['agency_name']} • ${agency['agency_code']}'),
              )).toList(),
              onChanged: (value) => setDialogState(() => agencyId = value ?? agencyId),
            ),
            TextField(controller: zoonlId, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Agent ZOONL ID')),
            const SizedBox(height: 6),
            const Text('A separate numeric Official Top-up ID is generated. The existing ZOONL / streamer ID stays unchanged.',
              style: TextStyle(color: _muted, fontSize: 11)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () {
              if (zoonlId.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter the agent ZOONL ID.')));
                return;
              }
              Navigator.pop(dialogContext, true);
            }, child: const Text('ASSIGN AGENT')),
          ],
        ),
      ),
    );
    try {
      if (confirmed != true) return;
      final result = await Backend.client.rpc('owner_assign_topup_agent', params: {
        'p_agency_id': agencyId,
        'p_agent_zoonl_id': zoonlId.text.trim(),
      });
      final data = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Top-up agent assigned. Official ID: ${data['official_topup_id'] ?? 'created'}')));
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Top-up agent assignment failed: $error')));
    } finally {
      zoonlId.dispose();
    }
  }

  Future<void> _allocateTopupStock(Map<String, dynamic> agent) async {
    final amount = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text('Allocate coins • ID ${agent['official_topup_id']}'),
        content: TextField(controller: amount, keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Coins to add to agent stock')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          FilledButton(onPressed: () {
            final value = int.tryParse(amount.text.trim());
            if (value == null || value <= 0) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid coin amount.')));
              return;
            }
            Navigator.pop(dialogContext, true);
          }, child: const Text('ALLOCATE')),
        ],
      ),
    );
    try {
      if (confirmed != true) return;
      await Backend.client.rpc('owner_allocate_topup_agent_coins', params: {
        'p_member_id': agent['member_id'],
        'p_coins': int.parse(amount.text.trim()),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Top-up stock allocated.')));
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Top-up stock allocation failed: $error')));
    } finally {
      amount.dispose();
    }
  }



  Future<void> _setTopupAgentCommission(Map<String, dynamic> agent) async {
    final controller = TextEditingController(text: (agent['commission_percent'] ?? 0).toString());
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('SET TOP-UP AGENT COMMISSION'),
          content: TextField(controller: controller, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Commission percentage', suffixText: '%')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () {
              final value = double.tryParse(controller.text.trim());
              if (value == null || value < 0 || value > 100) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a percentage from 0 to 100.')));
                return;
              }
              Navigator.pop(ctx, true);
            }, child: const Text('SAVE')),
          ],
        ),
      );
      if (confirmed != true) return;
      await Backend.client.rpc('owner_set_topup_agent_commission', params: {
        'p_member_id': agent['member_id'],
        'p_commission_percent': double.parse(controller.text.trim()),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Agent commission updated.')));
        await _loadRecords();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Commission update failed: $e')));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _reviewTopupAgentCreditRequests() async {
    try {
      final raw = await Backend.client.rpc('owner_list_topup_agent_credit_requests');
      var rows = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('TOP-UP AGENT CREDIT REQUESTS'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: rows.isEmpty
                  ? const Center(child: Text('No agent credit requests yet.'))
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) {
                        final row = rows[i];
                        final pending = row['status'] == 'pending';
                        return Card(child: ListTile(
                          title: Text('${row['agent_name'] ?? 'Agent'} • ZOONL ID ${row['agent_zoonl_id'] ?? '—'}'),
                          subtitle: Text('Agency: ${row['agency_name'] ?? '—'}\nRequested: ${row['requested_coins'] ?? 0} coins • Earned commission: \$ ${row['commission_earned_usd'] ?? 0}\nStatus: ${(row['status'] ?? '').toString().toUpperCase()}'),
                          isThreeLine: true,
                          trailing: pending ? PopupMenuButton<String>(
                            onSelected: (decision) async {
                              final note = TextEditingController();
                              try {
                                if (decision == 'rejected') {
                                  final value = await showDialog<String>(context: ctx, builder: (dctx) => AlertDialog(
                                    title: const Text('Reject credit request'),
                                    content: TextField(controller: note, decoration: const InputDecoration(labelText: 'Reason (optional)')),
                                    actions: [TextButton(onPressed: () => Navigator.pop(dctx), child: const Text('CANCEL')), FilledButton(onPressed: () => Navigator.pop(dctx, note.text.trim()), child: const Text('REJECT'))],
                                  ));
                                  if (value == null) return;
                                }
                                await Backend.client.rpc('owner_review_topup_agent_credit_request', params: {
                                  'p_request_id': row['id'],
                                  'p_decision': decision,
                                  'p_review_note': note.text.trim(),
                                });
                                final refreshed = await Backend.client.rpc('owner_list_topup_agent_credit_requests');
                                rows = refreshed is List ? refreshed.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
                                setDialogState(() {});
                                await _loadRecords();
                              } catch (e) {
                                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Request review failed: $e')));
                              } finally {
                                note.dispose();
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'approved', child: Text('Approve and allocate')),
                              PopupMenuItem(value: 'rejected', child: Text('Reject')),
                            ],
                          ) : Text((row['status'] ?? '').toString().toUpperCase()),
                        ));
                      },
                    ),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE'))],
          ),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load credit requests: $e')));
    }
  }

  Future<void> _setTopupAgencyWhatsapp(Map<String,dynamic> agent) async {
    final controller = TextEditingController();
    try {
      final row = await Backend.client.from('agencies')
          .select('official_whatsapp_number')
          .eq('id', agent['agency_id'])
          .maybeSingle();
      controller.text = (row?['official_whatsapp_number'] ?? '').toString();
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFFF8F3FC),
          title: Text('Official WhatsApp • ' + (agent['agency_name'] ?? 'Agency').toString()),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'WhatsApp number with country code', hintText: '+971...'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('SAVE')),
          ],
        ),
      );
      if (confirmed != true) return;
      await Backend.client.rpc('owner_set_agency_official_whatsapp', params: {
        'p_agency_id': agent['agency_id'],
        'p_number': controller.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Official agency WhatsApp saved.')));
        await _loadRecords();
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('WhatsApp contact could not be saved: $error')));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _showTopupAgentHistory(Map<String,dynamic> agent) async {
    try {
      final raw=await Backend.client.rpc('owner_list_topup_agent_transactions',params:{
        'p_member_id':agent['member_id'],'p_limit':200,
      });
      final rows=raw is List?raw.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList():<Map<String,dynamic>>[];
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
        backgroundColor:const Color(0xFFF8F3FC),
        title:Text('Top-up History • Agent #${agent['official_topup_id']}',style:const TextStyle(color:Color(0xFF5A3B7B),fontWeight:FontWeight.w900)),
        content:SizedBox(width:520,height:460,child:rows.isEmpty?const Center(child:Text('No top-up transactions recorded yet.')):
          ListView.separated(itemCount:rows.length,separatorBuilder:(_,__)=>const Divider(height:1),itemBuilder:(_,i){
            final row=rows[i];final dt=DateTime.tryParse((row['created_at']??'').toString())?.toLocal();
            return ListTile(leading:const Icon(Icons.receipt_long,color:Color(0xFF8C64B4)),
              title:Text('${row['coins']??0} coins • ${row['receiver_name']??'User'}'),
              subtitle:Text('To ZOONL ID ${row['receiver_zoonl_id']??'N/A'} • ${dt??''}'));
          })),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('CLOSE'))],
      ));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Top-up history could not load: $e')));}
  }

  Future<void> _showUserFinancialDetail(Map<String, dynamic> userRow) async {
    final zoonlId = (userRow['zoonl_id'] ?? '').toString();
    if (zoonlId.isEmpty) return;
    try {
      final raw = await Backend.client.rpc(
        'get_owner_user_financial_detail',
        params: {'p_zoonl_id': zoonlId},
      );
      final detail = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      final user = detail['user'] is Map ? Map<String, dynamic>.from(detail['user']) : <String, dynamic>{};
      final wallet = detail['wallet'] is Map ? Map<String, dynamic>.from(detail['wallet']) : <String, dynamic>{};
      final transactions = detail['transactions'] is List
          ? (detail['transactions'] as List).whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: Text('${user['display_name'] ?? 'ZOONL User'} • #$zoonlId',
              style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
          content: SizedBox(
            width: 560,
            height: 560,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                Chip(label: Text('Coins: ${wallet['coins'] ?? 0}')),
                Chip(label: Text('Diamonds: ${wallet['diamonds'] ?? 0}')),
                Chip(label: Text(user['is_restricted'] == true ? 'RESTRICTED' : 'ACTIVE')),
              ]),
              Text('Country: ${user['country'] ?? '—'} • Created: ${(user['created_at'] ?? '—').toString().split('T').first}',
                  style: const TextStyle(color: _muted, fontSize: 11)),
              const Divider(),
              const Text('WALLET TRANSACTION HISTORY',
                  style: TextStyle(color: _gold, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Expanded(
                child: transactions.isEmpty
                    ? const Center(child: Text('No wallet transactions recorded.', style: TextStyle(color: _muted)))
                    : ListView.separated(
                        itemCount: transactions.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, index) {
                          final tx = transactions[index];
                          final date = DateTime.tryParse((tx['created_at'] ?? '').toString())?.toLocal();
                          final agency = (tx['agency_name'] ?? '').toString();
                          final agent = (tx['agent_zoonl_id'] ?? '').toString();
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${tx['transaction_type'] ?? 'Transaction'} • ${tx['amount'] ?? 0} ${tx['currency'] ?? ''}',
                                style: const TextStyle(color: _portalText, fontWeight: FontWeight.w800, fontSize: 12)),
                            subtitle: Text([
                              (tx['description'] ?? '').toString(),
                              if (agency.isNotEmpty) 'Agency: $agency',
                              if (agent.isNotEmpty) 'Agent ZOONL ID: $agent',
                              if (tx['official_topup_id'] != null) 'Agent number: #${tx['official_topup_id']}',
                              date?.toString() ?? '',
                            ].where((value) => value.isNotEmpty).join(' • '),
                                style: const TextStyle(color: _muted, fontSize: 10)),
                          );
                        },
                      ),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CLOSE'))],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('User wallet detail could not load: $error')),
        );
      }
    }
  }

  Future<void> _openAgencyStatement(Map<String, dynamic> row) async {
    final path = (row['storage_path'] ?? '').toString();
    final fileName = (row['file_name'] ?? 'ZOONL_Agency_Statement.pdf').toString();
    if (path.isEmpty) return;
    try {
      final bytes = await Backend.client.storage
          .from('agency-documents-private')
          .download(path);
      await Printing.layoutPdf(
        name: fileName,
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Agency statement could not be opened: $error')),
        );
      }
    }
  }

  Future<void> _loadRecords() async {
    if (selected == 0 || selected == 14 || selected == 15 || selected == 17) {
      setState(() { loading = false; error = null; records = []; });
      return;
    }
    setState(() { loading = true; error = null; });
    try {
      final List<Map<String, dynamic>> rows;
      if (selected == 3) {
        final raw = await Backend.client.rpc('get_owner_user_directory');
        rows = raw is List
            ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      } else if (selected == 4) {
        final raw = await Backend.client.rpc('get_owner_wallet_directory');
        rows = raw is List
            ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      } else if (selected == 1) {
        final raw = await Backend.client.rpc('get_owner_admin_directory');
        rows = raw is List
            ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      } else if (selected == 19) {
        rows = (await Backend.client
            .from('user_reports')
            .select('*')
            .order('created_at', ascending: false)
            .limit(100))
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      } else if (selected == 20) {
        rows = (await Backend.client
            .from('agency_monthly_statements')
            .select('id,agency_id,agency_owner_id,month_start,storage_path,file_name,totals,uploaded_at,agencies(agency_name,agency_code)')
            .order('month_start', ascending: false)
            .limit(200))
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      } else if (selected == 18) {
        final raw = await Backend.client.rpc('owner_list_topup_agents');
        rows = raw is List
            ? raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
            : <Map<String, dynamic>>[];
      } else if (selected == 16) {
        rows = (await Backend.client
            .from('host_applications')
            .select('id,user_id,application_status,registration_source,agency_id,agency_code,created_at,review_note')
            .order('created_at', ascending: false)
            .limit(100))
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      } else {
        rows = await Backend.fetchPortalRows(_table);
      }
      if (!mounted) return;
      setState(() { records = rows; loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { error = e.toString(); loading = false; records = []; });
    }
  }

  void _select(int index) {
    setState(() { selected = index; });
    _loadRecords();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _portalHeader('OWNER MASTER CONTROL', 'OFFICIAL OWNER • ZOONL ID 10001', Icons.workspace_premium),
      SizedBox(
        height: 58,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          itemCount: sections.length,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: ChoiceChip(
              label: Text(sections[i].title),
              selected: selected == i,
              onSelected: (_) => _select(i),
              selectedColor: _gold.withOpacity(.22),
              backgroundColor: _panel,
              labelStyle: TextStyle(color: selected == i ? _portalText : _muted, fontSize: 11, fontWeight: FontWeight.w700),
              side: BorderSide(color: selected == i ? _gold : _portalBorder),
            ),
          ),
        ),
      ),
      Expanded(child: _ownerSectionContent()),
    ]);
  }

  Widget _ownerSectionContent() {
    if (selected == 0) return _overview();
    if (selected == 2) return const OwnerAgencyReviewScreen();
    if (selected == 14) {
      return const ZoonlCosmeticCatalogScreen(
        bagOnly: false,
        ownerManagement: true,
      );
    }
    if (selected == 15) return const SvipOwnerControlScreen();
    if (selected == 17) return const OwnerEarningSettingsScreen();
    return _records();
  }

  Widget _overview() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _portalCard('PLATFORM AUTHORITY', 'Owner authority is verified through the Supabase is_zoonl_owner() function. Public ID alone never grants access.', Icons.verified_user),
      const SizedBox(height: 12),
      _portalGrid([
        ('Admin Registry', 'Permission rows', Icons.admin_panel_settings),
        ('Agency Registry', 'Applications', Icons.business),
        ('User Directory', 'Profiles', Icons.people),
        ('Wallet Accounts', 'Wallet records', Icons.account_balance_wallet),
        ('Top-up & Transactions', 'Ledger records', Icons.receipt_long),
        ('Gift Catalogue', 'Gift records', Icons.card_giftcard),
        ('Live Operations', 'Room records', Icons.live_tv),
        ('Security & Audit', 'Administrative history', Icons.security),
        ('Owner Settings', 'Platform settings', Icons.settings),
        ('Manual Top-up Requests', 'Approve or reject receipts', Icons.payments),
        ('Payment Channels', 'Payment destinations', Icons.account_balance),
        ('Withdrawal Requests', 'Payout records', Icons.request_quote),
        ('SVIP Membership', 'Price, duration and top-up rewards', Icons.diamond),
        ('Host Verification', 'Review adult ID submissions', Icons.verified_user),
      ]),
      const SizedBox(height: 14),
      _portalCard('OWNER-ONLY OPERATIONS', 'Admin permissions, official role issuance, coin adjustments, agency approvals and payout decisions must be completed by trusted server functions. The portal reads protected records and never fabricates balances or approvals.', Icons.lock),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: () => _select(1),
        icon: const Icon(Icons.admin_panel_settings),
        label: const Text('OPEN ADMIN REGISTRY'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(2),
        icon: const Icon(Icons.business),
        label: const Text('OPEN AGENCY REGISTRY'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(16),
        icon: const Icon(Icons.how_to_reg),
        label: const Text('OPEN HOST APPLICATIONS'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(5),
        icon: const Icon(Icons.account_balance_wallet),
        label: const Text('OPEN WALLET & TOP-UP RECORDS'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(17),
        icon: const Icon(Icons.monetization_on_outlined),
        label: const Text('OPEN EARNING RULES & SALARY SETTINGS'),
      ),
      OutlinedButton.icon(
        onPressed: () => _select(20),
        icon: const Icon(Icons.archive_outlined),
        label: const Text('OPEN AGENCY MONTHLY STATEMENTS'),
      ),
    ],
  );

  Widget _portalGrid(List<(String, String, IconData)> items) => GridView.count(
    crossAxisCount: 2,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 9,
    crossAxisSpacing: 9,
    childAspectRatio: 1.65,
    children: [
      for (int i = 0; i < items.length; i++)
        InkWell(
          onTap: () => _select(i + 1),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _portalBorder)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(items[i].$3, color: _gold, size: 23),
              const SizedBox(height: 7),
              Text(items[i].$1, style: const TextStyle(color: _portalText, fontWeight: FontWeight.w700, fontSize: 12)),
              Text(items[i].$2, style: const TextStyle(color: _muted, fontSize: 10)),
            ]),
          ),
        ),
    ],
  );

  Widget _records() {
    final filtered = records.where((row) => row.toString().toLowerCase().contains(search.text.toLowerCase())).toList();
    return Column(children: [
      if (selected == 18)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: loading ? null : _assignTopupAgent, icon: const Icon(Icons.person_add_alt_1), label: const Text('ASSIGN AGENT')),
            OutlinedButton.icon(onPressed: loading ? null : _reviewTopupAgentCreditRequests, icon: const Icon(Icons.request_quote_outlined), label: const Text('CREDIT REQUESTS')),
          ]),
        ),
      if (selected == 11)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: FilledButton.icon(
            onPressed: loading ? null : () => _editTopupChannel(),
            icon: const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 24),
            label: const Text('ADD PAYMENT CHANNEL'),
          ),
        ),
      if (selected == 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: FilledButton.icon(
            onPressed: _manageOfficialAdmin,
            icon: const Icon(Icons.admin_panel_settings),
            label: const Text('CREATE / UPDATE / REVOKE OFFICIAL ADMIN'),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: TextField(
          controller: search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search records'),
        ),
      ),
      if (loading) const LinearProgressIndicator(color: _gold),
      if (error != null) Padding(padding: const EdgeInsets.all(16), child: Text('Could not load $_table: $error', style: const TextStyle(color: Color(0xFFE47777)))),
      Expanded(
        child: filtered.isEmpty && !loading && error == null
            ? const Center(child: Text('No records returned by the connected database.', style: TextStyle(color: _muted)))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final row = filtered[i];
                  final title = selected == 10
                      ? 'Manual Top-up • ${row['amount_usd'] ?? 0} USD'
                      : selected == 12
                      ? 'Withdrawal • ${row['amount'] ?? 0} ${row['currency'] ?? ''}'
                      : selected == 20
                      ? '${(row['agencies'] is Map ? row['agencies']['agency_name'] : 'Agency')} • ${(row['month_start'] ?? '').toString().substring(0, 7)}'
                      : selected == 18 || selected == 1 || selected == 3 || selected == 4
                      ? (row['display_name'] ?? row['zoonl_id'] ?? 'ZOONL User')
                      : selected == 19
                          ? '${row['report_type'] ?? 'User report'} • ${row['status'] ?? 'pending'}'
                          : row['display_name'] ?? row['agency_name'] ?? row['name'] ?? row['id'] ?? 'Database record';
                  final statementTotals = row['totals'] is Map
                      ? Map<String, dynamic>.from(row['totals'])
                      : <String, dynamic>{};
                  final rowSubtitle = selected == 20
                      ? 'Agency ID: ${row['agencies'] is Map ? row['agencies']['agency_code'] ?? '—' : '—'} • Gross: ${statementTotals['gross_diamonds'] ?? 0} • Agency: ${statementTotals['agency_commission_diamonds'] ?? 0} • Host: ${statementTotals['host_earning_diamonds'] ?? 0} Diamonds'
                      : selected == 18
                      ? 'Official Top-up ID: ${row['official_topup_id']} • ZOONL ID: ${row['zoonl_id']} • Stock: ${row['topup_balance_coins']} coins • Commission: ${row['commission_percent'] ?? 0}% • Earned: \$ ${row['commission_earned_usd'] ?? 0} • PIN: ${row['pin_is_set'] == true ? 'SET' : 'NOT SET'} • ${row['agency_name']}'
                      : selected == 1
                          ? 'Admin ID: ${row['official_admin_id'] ?? 'Not assigned'} • ZOONL ID: ${row['zoonl_id'] ?? 'N/A'} • ${row['admin_role'] ?? 'Admin'} • ${row['is_active'] == true ? 'ACTIVE' : 'REVOKED'}'
                          : selected == 4
                              ? 'ZOONL ID: ${row['zoonl_id'] ?? 'N/A'} • Coins: ${row['coins'] ?? 0} • Diamonds: ${row['diamonds'] ?? 0} • ${row['country'] ?? ''}'
                      : selected == 3
                              ? 'ZOONL ID: ${row['zoonl_id'] ?? 'N/A'} • ${row['country'] ?? ''} • ${row['is_blocked'] == true ? 'PERMANENTLY RESTRICTED' : 'ACTIVE'}${(row['block_reason'] ?? '').toString().isEmpty ? '' : ' • Reason: ${row['block_reason']}'}'
                              : selected == 19
                                  ? 'Reported user: ${row['reported_user_id'] ?? 'N/A'} • Reporter: ${row['reporter_id'] ?? 'N/A'} • ${row['description'] ?? ''}'
                                  : selected == 12
                                      ? 'Status: ${(row['request_status'] ?? 'pending').toString().toUpperCase()} • Payout: ${row['payout_method'] ?? '—'} • 24h due: ${row['processing_due_at'] ?? 'Not recorded'}'
                                      : selected == 10
                                          ? 'Status: ${(row['request_status'] ?? 'pending').toString().toUpperCase()} • Base: ${row['base_coins'] ?? row['coins'] ?? 0} • Bonus: ${row['bonus_percent'] ?? 0}% (+${row['bonus_coins'] ?? 0}) • Total: ${row['coins'] ?? 0} Coins • Ref: ${row['payment_reference'] ?? '—'}'
                                          : row.entries.take(5).map((e) => '${e.key}: ${e.value}').join(' • ');
                  return Card(
                    color: _panel,
                    child: ListTile(
                      leading: Icon(
                        selected == 1 ? Icons.admin_panel_settings_rounded : Icons.storage_outlined,
                        color: _gold,
                      ),
                      title: Text(title.toString(), style: const TextStyle(color: _portalText, fontWeight: FontWeight.w700)),
                      subtitle: Text(rowSubtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 10)),
                      trailing: selected == 20
                          ? IconButton(
                              tooltip: 'Open / save PDF statement',
                              icon: const Icon(Icons.download_rounded, color: _gold),
                              onPressed: () => _openAgencyStatement(row),
                            )
                          : selected == 3
                          ? PopupMenuButton<String>(
                              onSelected: (action) => _setUserRestriction(row, action == 'block'),
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: row['is_blocked'] == true ? 'unblock' : 'block',
                                  child: Text(row['is_blocked'] == true ? 'Lift permanent block' : 'Permanently block user'),
                                ),
                              ],
                            )
                          : selected == 19 && (row['status'] ?? 'pending') == 'pending'
                          ? PopupMenuButton<String>(
                              onSelected: (status) => _reviewUserReport(row, status),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'reviewed', child: Text('Mark Reviewed')),
                                PopupMenuItem(value: 'resolved', child: Text('Resolve Report')),
                                PopupMenuItem(value: 'rejected', child: Text('Reject Report')),
                              ],
                            )
                          : selected == 18
                          ? PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'allocate') _allocateTopupStock(row);
                                if (action == 'history') _showTopupAgentHistory(row);
                                if (action == 'whatsapp') _setTopupAgencyWhatsapp(row);
                                if (action == 'commission') _setTopupAgentCommission(row);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'allocate', child: Text('Allocate coins')),
                                PopupMenuItem(value: 'history', child: Text('View top-up history')),
                                PopupMenuItem(value: 'whatsapp', child: Text('Set official WhatsApp')),
                                PopupMenuItem(value: 'commission', child: Text('Set agent commission %')),
                              ],
                            )
                          : selected == 11
                           ? PopupMenuButton<String>(
                               onSelected: (action) {
                                 if (action == 'edit') _editTopupChannel(row);
                                 if (action == 'toggle') _toggleTopupChannel(row);
                               },
                               itemBuilder: (_) => [
                                 const PopupMenuItem(value: 'edit', child: Text('Edit channel')),
                                 PopupMenuItem(
                                   value: 'toggle',
                                   child: Text(row['is_active'] == true ? 'Disable channel' : 'Enable channel'),
                                 ),
                               ],
                             )
                           : selected == 6
                          ? IconButton(
                              tooltip: 'Edit gift coin price',
                              icon: const Icon(Icons.edit, color: _gold),
                              onPressed: () => _editGiftPrice(row),
                            )
                          : selected == 12 && ['pending', 'under_review', 'approved'].contains((row['request_status'] ?? '').toString())
                              ? PopupMenuButton<String>(
                                  onSelected: (decision) => _reviewWithdrawal(row, decision),
                                  itemBuilder: (_) => [
                                    if (row['request_status'] == 'pending')
                                      const PopupMenuItem(value: 'under_review', child: Text('Move to Under Review')),
                                    if (row['request_status'] == 'pending' || row['request_status'] == 'under_review')
                                      const PopupMenuItem(value: 'approved', child: Text('Approve')),
                                    if (row['request_status'] == 'pending' || row['request_status'] == 'under_review' || row['request_status'] == 'approved')
                                      const PopupMenuItem(value: 'rejected', child: Text('Reject and Refund')),
                                    if (row['request_status'] == 'approved')
                                      const PopupMenuItem(value: 'paid', child: Text('Mark Paid with Reference')),
                                  ],
                                )
                          : selected == 13 || (selected == 10 && (row['request_status'] ?? '') == 'pending') ||
                                  (selected == 16 && (row['application_status'] ?? '') == 'pending')
                              ? PopupMenuButton<String>(
                                  onSelected: (decision) {
                                    if (selected == 10 && decision == 'preview') {
                                      _previewManualTopupReceipt(row);
                                    } else if (selected == 10) {
                                      _reviewManualTopup(row, decision);
                                    } else if (selected == 13 && decision == 'preview') {
                                      _previewHostVerification(row);
                                    } else if (selected == 13) {
                                      _reviewHostVerification(row, decision);
                                    } else {
                                      _reviewHostApplication(row, decision);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    if (selected == 10)
                                      const PopupMenuItem(value: 'preview', child: Text('Preview payment slip')),
                                    if (selected == 13)
                                      const PopupMenuItem(value: 'preview', child: Text('Preview private ID files')),
                                    if (selected != 13 || (row['verification_status'] ?? '') == 'pending')
                                      const PopupMenuItem(value: 'approved', child: Text('Approve')),
                                    if (selected != 13 || (row['verification_status'] ?? '') == 'pending')
                                      const PopupMenuItem(value: 'rejected', child: Text('Reject')),
                                  ],
                                )
                              : const Icon(Icons.chevron_right, color: _gold),
                      onTap: selected == 3 || selected == 4
                          ? () => _showUserFinancialDetail(row)
                          : selected == 20 || selected == 18 || selected == 6 || selected == 11 || selected == 13 ||
                              (selected == 19 && (row['status'] ?? 'pending') == 'pending') ||
                              (selected == 10 && (row['request_status'] ?? '') == 'pending') ||
                              (selected == 12 && ['pending', 'under_review', 'approved'].contains((row['request_status'] ?? '').toString())) ||
                              (selected == 16 && (row['application_status'] ?? '') == 'pending')
                          ? null
                          : () => showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: _panel,
                          title: Text(title.toString(), style: const TextStyle(color: _gold)),
                          content: SingleChildScrollView(child: Text(row.entries.map((e) => '${e.key}: ${e.value}').join('\n'), style: const TextStyle(color: _muted, fontSize: 12))),
                          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CLOSE'))],
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: OutlinedButton.icon(onPressed: loading ? null : _loadRecords, icon: const Icon(Icons.refresh), label: const Text('REFRESH DATABASE RECORDS')),
      ),
    ]);
  }
}

class AdminOperationsPortalScreen extends StatelessWidget {
  final Map<String, bool> permissions;
  const AdminOperationsPortalScreen({super.key, required this.permissions});

  @override
  Widget build(BuildContext context) {
    final granted = permissions.entries.where((e) => e.value).toList();
    return Column(children: [
      _portalHeader('ADMIN OPERATIONS PORTAL', 'ONLY OWNER-GRANTED PERMISSIONS', Icons.admin_panel_settings),
      Expanded(child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _portalCard('YOUR ACCESS SCOPE', 'Only permissions confirmed by is_zoonl_admin_allowed() are shown. Missing permissions remain unavailable.', Icons.verified_user),
          const SizedBox(height: 12),
          for (final item in granted)
            Card(
              color: _panel,
              child: ListTile(
                leading: const Icon(Icons.check_circle_outline, color: _teal),
                title: Text(item.key.replaceAll('_', ' ').toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                subtitle: const Text('Permission verified by Supabase', style: TextStyle(color: _muted, fontSize: 11)),
                trailing: const Icon(Icons.lock_open, color: _teal),
              ),
            ),
          AdminActionsPanel(permissions: permissions),
          const SizedBox(height: 12),
          _portalCard('SECURITY RULE', 'Admin cannot grant permissions, issue Owner identity, change owner settings or exceed the limits granted by the Owner.', Icons.shield),
        ],
      )),
    ]);
  }
}

class AgencyPortalScreen extends StatefulWidget {
  const AgencyPortalScreen({super.key});
  @override
  State<AgencyPortalScreen> createState() => _AgencyPortalScreenState();
}

class _AgencyPortalScreenState extends State<AgencyPortalScreen> {
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> rows = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      final result = await Backend.fetchPortalRows('agency_applications');
      if (!mounted) return;
      setState(() { rows = result; loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { error = e.toString(); loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    appBar: AppBar(title: const Text('Agency & Creator Portal')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      _portalHeader('OFFICIAL AGENCY CENTER', 'STREAMER • TOP-UP • COMBINED AGENCY', Icons.business_center),
      const SizedBox(height: 14),
      _portalCard('AGENCY APPLICATIONS', 'Application records below are loaded from the connected agency_applications table. Approval and official agency ID issuance remain Owner-authorized server operations.', Icons.assignment),
      const SizedBox(height: 10),
      FilledButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HostVerificationScreen())), icon: const Icon(Icons.verified_user), label: const Text('HOST ID VERIFICATION (18+)')),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const OfficialAgencyPortalScreen())), icon: const Icon(Icons.add_business), label: const Text('START OFFICIAL AGENCY REQUEST')),
      const SizedBox(height: 14),
      if (loading) const Center(child: CircularProgressIndicator(color: _gold)),
      if (error != null) Text('Agency records could not be loaded: $error', style: const TextStyle(color: Color(0xFFE47777))),
      if (!loading && error == null && rows.isEmpty)
        const Padding(padding: EdgeInsets.all(20), child: Text('No agency application records returned.', textAlign: TextAlign.center, style: TextStyle(color: _muted))),
      for (final row in rows)
        Card(color: _panel, child: ListTile(
          leading: const Icon(Icons.business, color: _gold),
          title: Text((row['agency_name'] ?? row['name'] ?? row['id'] ?? 'Agency application').toString(), style: const TextStyle(color: _portalText)),
          subtitle: Text(row.entries.take(4).map((e) => '${e.key}: ${e.value}').join(' • '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 10)),
        )),
      OutlinedButton.icon(onPressed: loading ? null : _load, icon: const Icon(Icons.refresh), label: const Text('REFRESH')),
    ]),
  );

  Future<void> _submitHostVerification() async {
    final legalName = TextEditingController();
    final country = TextEditingController();
    final dob = TextEditingController();
    XFile? front;
    XFile? back;
    XFile? selfie;

    Future<void> pickDate(StateSetter setDialogState) async {
      final now = DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: DateTime(now.year - 18, now.month, now.day),
        firstDate: DateTime(1900),
        lastDate: now,
        helpText: 'SELECT DATE OF BIRTH',
      );
      if (picked == null) return;
      setDialogState(() {
        dob.text =
            '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}-'
            '${picked.day.toString().padLeft(2, '0')}';
      });
    }

    final values = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('Host identity verification (18+)'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: legalName, decoration: const InputDecoration(labelText: 'Legal name')),
                  TextField(controller: country, decoration: const InputDecoration(labelText: 'Country')),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Date of birth'),
                    subtitle: Text(dob.text.isEmpty ? 'Select date' : dob.text),
                    trailing: const Icon(Icons.calendar_month),
                    onTap: () => pickDate(setDialogState),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (file != null) setDialogState(() => front = file);
                    },
                    icon: const Icon(Icons.credit_card),
                    label: Text(front == null ? 'ID FRONT' : 'FRONT: ${front!.name}'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (file != null) setDialogState(() => back = file);
                    },
                    icon: const Icon(Icons.credit_card),
                    label: Text(back == null ? 'ID BACK' : 'BACK: ${back!.name}'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (file != null) setDialogState(() => selfie = file);
                    },
                    icon: const Icon(Icons.person_pin),
                    label: Text(selfie == null ? 'SELFIE WITH ID' : 'SELFIE: ${selfie!.name}'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Verification is restricted to adults aged 18 or older. Documents are uploaded to private storage.',
                    style: TextStyle(color: _muted, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(
              onPressed: () {
                final birthDate = DateTime.tryParse(dob.text);
                final now = DateTime.now();
                final adultCutoff = DateTime(now.year - 18, now.month, now.day);
                if (legalName.text.trim().length < 3 ||
                    country.text.trim().isEmpty ||
                    birthDate == null ||
                    birthDate.isAfter(adultCutoff) ||
                    front == null ||
                    back == null ||
                    selfie == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Adults only. Complete legal name, date, country and all three ID images.')),
                  );
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('SUBMIT FOR REVIEW'),
            ),
          ],
        ),
      ),
    );

    try {
      if (values != true || front == null || back == null || selfie == null) return;
      final user = Backend.currentUser;
      if (user == null) throw StateError('Login required.');
      Future<String> upload(XFile file, String label) async {
        final extension = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : 'jpg';
        final path = '${user.id}/${label}_${DateTime.now().microsecondsSinceEpoch}.$extension';
        await Backend.client.storage.from('host-kyc-private').uploadBinary(
          path,
          await file.readAsBytes(),
          fileOptions: FileOptions(contentType: file.mimeType ?? 'image/jpeg', upsert: false),
        );
        return path;
      }

      final frontPath = await upload(front!, 'id_front');
      final backPath = await upload(back!, 'id_back');
      final selfiePath = await upload(selfie!, 'selfie_with_id');
      await Backend.client.rpc(
        'submit_host_verification',
        params: {
          'p_legal_name': legalName.text.trim(),
          'p_date_of_birth': dob.text,
          'p_country': country.text.trim(),
          'p_id_front_path': frontPath,
          'p_id_back_path': backPath,
          'p_selfie_with_id_path': selfiePath,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Host verification submitted for Owner review.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Host verification failed: $error')),
        );
      }
    } finally {
      legalName.dispose();
      country.dispose();
      dob.dispose();
    }
  }

  Future<void> _agencyApplicationInfo(BuildContext context) async {
    final name = TextEditingController();
    final country = TextEditingController();
    final phone = TextEditingController();
    final whatsapp = TextEditingController();
    final depositReference = TextEditingController();
    XFile? receipt;
    var agencyType = 'streamer';

    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('Agency application', style: TextStyle(color: _gold)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Agency name')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: agencyType,
                    decoration: const InputDecoration(labelText: 'Agency type'),
                    items: const [
                      DropdownMenuItem(value: 'streamer', child: Text('Streamer Agency')),
                      DropdownMenuItem(value: 'topup', child: Text('Top-up Agency')),
                      DropdownMenuItem(value: 'both', child: Text('Both')),
                    ],
                    onChanged: (value) => setDialogState(() => agencyType = value ?? 'streamer'),
                  ),
                  TextField(controller: country, decoration: const InputDecoration(labelText: 'Country')),
                  TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Contact phone')),
                  TextField(controller: whatsapp, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp number')),
                  TextField(controller: depositReference, decoration: const InputDecoration(labelText: 'USD 300 deposit reference')),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
                      if (picked != null) setDialogState(() => receipt = picked);
                    },
                    icon: const Icon(Icons.receipt_long),
                    label: Text(receipt == null ? 'UPLOAD DEPOSIT RECEIPT' : receipt!.name),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty ||
                    country.text.trim().isEmpty ||
                    phone.text.trim().isEmpty ||
                    whatsapp.text.trim().isEmpty ||
                    depositReference.text.trim().isEmpty ||
                    receipt == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Complete all fields and attach the deposit receipt.')),
                  );
                  return;
                }
                Navigator.pop(dialogContext, {
                  'name': name.text.trim(),
                  'type': agencyType,
                  'country': country.text.trim(),
                  'phone': phone.text.trim(),
                  'whatsapp': whatsapp.text.trim(),
                  'reference': depositReference.text.trim(),
                  'receiptName': receipt!.name,
                });
              },
              child: const Text('SUBMIT APPLICATION'),
            ),
          ],
        ),
      ),
    );

    try {
      if (values == null || receipt == null) return;
      final user = Backend.currentUser;
      if (user == null) throw StateError('Login required.');
      final extension = receipt!.name.contains('.')
          ? receipt!.name.split('.').last.toLowerCase()
          : 'jpg';
      final path = '${user.id}/agency_deposit_${DateTime.now().microsecondsSinceEpoch}.$extension';
      final bytes = await receipt!.readAsBytes();
      await Backend.client.storage.from('agency-documents-private').uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(
          contentType: receipt!.mimeType ?? 'image/jpeg',
          upsert: false,
        ),
      );
      await Backend.client.rpc(
        'submit_agency_application',
        params: {
          'p_proposed_name': values['name'],
          'p_agency_type': values['type'],
          'p_contact_details': {
            'country': values['country'],
            'phone': values['phone'],
            'whatsapp': values['whatsapp'],
          },
          'p_deposit_reference': values['reference'],
          'p_deposit_receipt_path': path,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Agency application submitted for Owner review.')),
        );
        await _load();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Agency application failed: $error')),
        );
      }
    } finally {
      name.dispose();
      country.dispose();
      phone.dispose();
      whatsapp.dispose();
      depositReference.dispose();
    }
  }
}

class _PortalSection {
  final String title;
  final IconData icon;
  const _PortalSection(this.title, this.icon);
}

Widget _portalHeader(String title, String subtitle, IconData icon) => Container(
  margin: const EdgeInsets.fromLTRB(16, 14, 16, 8),
  padding: const EdgeInsets.all(17),
  decoration: BoxDecoration(
    gradient: const LinearGradient(colors: [Color(0xFFECE3F5), Color(0xFFF4DCE7), _bg]),
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: _gold.withOpacity(.55)),
  ),
  child: Row(children: [
    Container(width: 48, height: 48, decoration: BoxDecoration(color: _gold.withOpacity(.14), borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: _gold, size: 26)),
    const SizedBox(width: 13),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: _portalText, fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: .8)),
      const SizedBox(height: 4),
      Text(subtitle, style: const TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w700)),
    ])),
    const Icon(Icons.verified, color: _teal),
  ]),
);

Widget _portalCard(String title, String body, IconData icon) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(15),
  decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(15), border: Border.all(color: _portalBorder)),
  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: _gold, size: 24),
    const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: _portalText, fontSize: 12, fontWeight: FontWeight.w800)),
      const SizedBox(height: 5),
      Text(body, style: const TextStyle(color: _muted, fontSize: 11, height: 1.45)),
    ])),
  ]),
);
