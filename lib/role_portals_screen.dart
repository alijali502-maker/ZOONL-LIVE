import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/backend.dart';
import 'core/zoonl_theme.dart';
import 'event_control_screen.dart';

const Color _bg = ZoonlTheme.background;
const Color _panel = ZoonlTheme.surface;
const Color _raised = ZoonlTheme.surfaceRaised;
const Color _gold = ZoonlTheme.primary;
const Color _teal = ZoonlTheme.teal;
const Color _muted = ZoonlTheme.textSecondary;

class RolePortalGateScreen extends StatefulWidget {
  const RolePortalGateScreen({super.key});
  @override
  State<RolePortalGateScreen> createState() => _RolePortalGateScreenState();
}

class _RolePortalGateScreenState extends State<RolePortalGateScreen> {
  bool loading = true;
  bool owner = false;
  bool officialAdmin = false;
  String? officialAdminId;
  final Map<String, bool> adminPermissions = {};
  String? error;

  static const Map<String, String> permissionLabels = {
    'manage_users': 'User Management',
    'manage_topups': 'Top-up & Coin Management',
    'review_hosts': 'Host Verification Review',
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
      Map<String, dynamic>? role;
      final Map<String, bool> permissions = {};
      if (!isOwner) {
        role = await Backend.client.from('admin_roles')
            .select('official_admin_id,is_active')
            .eq('user_id', Backend.currentUserId!)
            .eq('is_active', true)
            .maybeSingle();
        for (final key in permissionLabels.keys) {
          permissions[key] = await Backend.isZoonlAdminAllowed(key);
        }
      }
      if (!mounted) return;
      setState(() {
        owner = isOwner;
        officialAdmin = !isOwner && role != null;
        officialAdminId = role?['official_admin_id']?.toString();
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
      backgroundColor: _bg,
      appBar: AppBar(title: const Text('Official Control Portals')),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: _gold))
          : error != null
              ? _message('Verification unavailable', error!)
              : owner
                  ? const OwnerMasterPortalScreen()
                  : officialAdmin
                      ? AdminOperationsPortalScreen(permissions: adminPermissions, officialAdminId: officialAdminId)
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
              Text(title, style: const TextStyle(color: _gold, fontSize: 19, fontWeight: FontWeight.w800)),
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
  final TextEditingController moderatorZoonlId = TextEditingController();
  bool moderatorBusy = false;
  final TextEditingController adminZoonlId = TextEditingController();
  final TextEditingController adminMaxCoins = TextEditingController(text: '1000');
  final TextEditingController adminDailyCoins = TextEditingController(text: '10000');
  bool adminBusy = false;
  String? adminMessage;
  final Map<String, bool> adminGrant = {
    'manage_users': false,
    'manage_topups': false,
    'review_hosts': false,
    'send_notifications': false,
    'view_reports': false,
    'manage_rooms': false,
  };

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
  ];

  static const List<String> _portalTables = [
    '',
    'owner_admin_permissions',
    'agency_applications',
    'profiles',
    'wallets',
    'wallet_transactions',
    'gifts',
    'live_rooms',
    'admin_audit_logs',
    'owner_control_settings',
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
    moderatorZoonlId.dispose();
    adminZoonlId.dispose();
    adminMaxCoins.dispose();
    adminDailyCoins.dispose();
    super.dispose();
  }

  Future<void> _loadRecords() async {
    if (selected == 0) {
      setState(() { loading = false; error = null; records = []; });
      return;
    }
    setState(() { loading = true; error = null; });
    try {
      final rows = await Backend.fetchPortalRows(_table);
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

  Future<void> _manageAdmin(String action) async {
    final id = adminZoonlId.text.trim();
    if (id.isEmpty || !RegExp(r'^[0-9]+  @override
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
              labelStyle: TextStyle(color: selected == i ? _gold : _muted, fontSize: 11, fontWeight: FontWeight.w700),
              side: BorderSide(color: selected == i ? _gold : const Color(0xFF1C5967)),
            ),
          ),
        ),
      ),
      Expanded(child: selected == 0 ? _overview() : _records()),
    ]);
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
        onPressed: () => _select(5),
        icon: const Icon(Icons.account_balance_wallet),
        label: const Text('OPEN WALLET & TOP-UP RECORDS'),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: () => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const EventControlScreen(),
          ),
        ),
        icon: const Icon(Icons.event_available),
        label: const Text('OPEN LIVE EVENT & REWARD CONTROL'),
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
            decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFF1C5967))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(items[i].$3, color: _gold, size: 23),
              const SizedBox(height: 7),
              Text(items[i].$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
              Text(items[i].$2, style: const TextStyle(color: _muted, fontSize: 10)),
            ]),
          ),
        ),
    ],
  );

  Future<void> _openAgencyReview(Map<String, dynamic> row) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AgencyApplicationReviewScreen(application: row),
      ),
    );
    if (changed == true) _loadRecords();
  }

  Future<void> _setLiveChatModerator(bool allowed) async {
    final zoonlId = moderatorZoonlId.text.trim();
    if (zoonlId.isEmpty || moderatorBusy) return;
    setState(() => moderatorBusy = true);
    try {
      await Backend.client.rpc('owner_set_live_chat_moderator', params: {
        'p_target_zoonl_id': zoonlId,
        'p_is_allowed': allowed,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(allowed
            ? 'Live chat moderation granted to ZOONL ID $zoonlId.'
            : 'Live chat moderation revoked from ZOONL ID $zoonlId.'),
      ));
      moderatorZoonlId.clear();
      await _loadRecords();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Permission update failed: $error')),
      );
    } finally {
      if (mounted) setState(() => moderatorBusy = false);
    }
  }

  Widget _liveChatModeratorControls() => Card(
    color: _panel,
    margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: _gold.withOpacity(.35)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.volume_off, color: _gold, size: 20),
          SizedBox(width: 8),
          Text('LIVE CHAT MODERATOR ACCESS',
            style: TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 12)),
        ]),
        const SizedBox(height: 6),
        const Text('Enter the Admin user’s numeric ZOONL ID. This permission only allows room chat mute / unmute.',
          style: TextStyle(color: _muted, fontSize: 11)),
        const SizedBox(height: 10),
        TextField(
          controller: moderatorZoonlId,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Admin ZOONL ID',
            prefixIcon: Icon(Icons.badge_outlined),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: moderatorBusy ? null : () => _setLiveChatModerator(true),
            icon: const Icon(Icons.verified_user),
            label: const Text('GRANT MUTE ACCESS'),
          ),
          OutlinedButton.icon(
            onPressed: moderatorBusy ? null : () => _setLiveChatModerator(false),
            icon: const Icon(Icons.remove_moderator),
            label: const Text('REVOKE'),
          ),
        ]),
        if (moderatorBusy) const Padding(
          padding: EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(color: _gold),
        ),
      ]),
    ),
  );

  Widget _records() {
    final filtered = records.where((row) => row.toString().toLowerCase().contains(search.text.toLowerCase())).toList();
    return Column(children: [
      if (selected == 1) _adminManagementControls(),
      if (selected == 1) _liveChatModeratorControls(),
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
                  final title = row['display_name'] ?? row['agency_name'] ?? row['name'] ?? row['id'] ?? 'Database record';
                  return Card(
                    color: _panel,
                    child: ListTile(
                      leading: const Icon(Icons.storage_outlined, color: _gold),
                      title: Text(title.toString(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      subtitle: Text(row.entries.take(5).map((e) => '${e.key}: ${e.value}').join(' • '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 10)),
                      trailing: selected == 2
                          ? IconButton(
                              tooltip: 'Review application',
                              onPressed: () => _openAgencyReview(row),
                              icon: const Icon(Icons.fact_check, color: _gold),
                            )
                          : const Icon(Icons.chevron_right, color: _gold),
                      onTap: selected == 2
                          ? () => _openAgencyReview(row)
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

class AdminOperationsPortalScreen extends StatefulWidget {
  final Map<String, bool> permissions;
  final String? officialAdminId;
  const AdminOperationsPortalScreen({super.key, required this.permissions, required this.officialAdminId});

  @override
  State<AdminOperationsPortalScreen> createState() => _AdminOperationsPortalScreenState();
}

class _AdminOperationsPortalScreenState extends State<AdminOperationsPortalScreen> {
  final _topupZoonlId = TextEditingController();
  final _warningZoonlId = TextEditingController();
  final _notificationZoonlId = TextEditingController();
  final _moderationZoonlId = TextEditingController();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _warningTitle = TextEditingController();
  final _warningMessage = TextEditingController();
  final _notificationTitle = TextEditingController();
  final _notificationMessage = TextEditingController();
  final _roomId = TextEditingController();
  final _duration = TextEditingController(text: '10');
  final _reason = TextEditingController();
  bool _busy = false;
  String? _status;

  bool _allowed(String key) => widget.permissions[key] == true;

  @override
  void dispose() {
    _topupZoonlId.dispose();
    _warningZoonlId.dispose();
    _notificationZoonlId.dispose();
    _moderationZoonlId.dispose();
    _amount.dispose();
    _description.dispose();
    _warningTitle.dispose();
    _warningMessage.dispose();
    _notificationTitle.dispose();
    _notificationMessage.dispose();
    _roomId.dispose();
    _duration.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run(String label, String rpc, Map<String, dynamic> params) async {
    if (_busy) return;
    setState(() { _busy = true; _status = null; });
    try {
      final result = await Backend.client.rpc(rpc, params: params);
      if (!mounted) return;
      setState(() => _status = '$label successful: $result');
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = '$label failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController controller, String label, {bool number = false, int lines = 1}) =>
    Padding(
      padding: const EdgeInsets.only(top: 9),
      child: TextField(
        controller: controller,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        maxLines: lines,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(labelText: label, filled: true, fillColor: _bg),
      ),
    );

  Widget _actionCard(String title, String detail, IconData icon, List<Widget> fields, VoidCallback action) =>
    Card(
      color: _panel,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, color: _gold),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: const TextStyle(color: _gold, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 5),
          Text(detail, style: const TextStyle(color: _muted, fontSize: 11)),
          ...fields,
          const SizedBox(height: 10),
          FilledButton(onPressed: _busy ? null : action, child: const Text('SUBMIT SECURELY')),
        ]),
      ),
    );

  @override
  Widget build(BuildContext context) {
    final granted = widget.permissions.entries.where((e) => e.value).toList();
    final canDoAnything = granted.isNotEmpty;
    return Column(children: [
      _portalHeader('ADMIN OPERATIONS PORTAL',
        'OFFICIAL ID: ${widget.officialAdminId ?? 'PENDING'} • OWNER-GRANTED PERMISSIONS',
        Icons.admin_panel_settings),
      Expanded(child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _portalCard('YOUR ACCESS SCOPE',
            canDoAnything
              ? 'Only server-confirmed permissions are enabled below. Every action is checked again by Supabase.'
              : 'Your Admin badge is active, but the Owner has not granted operational permissions. All actions remain locked.',
            Icons.verified_user),
          const SizedBox(height: 12),
          for (final item in granted)
            Card(color: _panel, child: ListTile(
              leading: const Icon(Icons.check_circle_outline, color: _teal),
              title: Text(item.key.replaceAll('_', ' ').toUpperCase(),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              subtitle: const Text('Permission verified by Supabase',
                style: TextStyle(color: _muted, fontSize: 11)),
              trailing: const Icon(Icons.lock_open, color: _teal),
            )),
          if (_allowed('manage_topups')) ...[
            const SizedBox(height: 12),
            _actionCard('USER TOP-UP', 'Server enforces the Owner-granted per-transaction and daily limits.',
              Icons.account_balance_wallet,
              [
                _field(_topupZoonlId, 'Target ZOONL ID', number: true),
                _field(_amount, 'Coins to add', number: true),
                _field(_description, 'Transaction description'),
              ],
              () {
                final amount = int.tryParse(_amount.text.trim());
                if (_topupZoonlId.text.trim().isEmpty || amount == null || amount <= 0) {
                  setState(() => _status = 'Enter a valid ZOONL ID and positive coin amount.');
                  return;
                }
                _run('Top-up', 'add_zoonl_coins', {
                  'p_zoonl_id': _topupZoonlId.text.trim(),
                  'p_amount': amount,
                  'p_description': _description.text.trim(),
                });
              }),
          ],
          if (_allowed('manage_users')) ...[
            const SizedBox(height: 12),
            _actionCard('SEND OFFICIAL WARNING', 'Sends a recorded warning to the selected ZOONL account.',
              Icons.warning_amber,
              [
                _field(_warningZoonlId, 'Target ZOONL ID', number: true),
                _field(_warningTitle, 'Warning title'),
                _field(_warningMessage, 'Warning message', lines: 3),
              ],
              () {
                if (_warningZoonlId.text.trim().isEmpty || _warningTitle.text.trim().length < 2 || _warningMessage.text.trim().length < 5) {
                  setState(() => _status = 'Complete target ID, title and warning message.');
                  return;
                }
                _run('Warning', 'admin_warn_user', {
                  'p_target_zoonl_id': _warningZoonlId.text.trim(),
                  'p_title': _warningTitle.text.trim(),
                  'p_warning_message': _warningMessage.text.trim(),
                });
              }),
          ],
          if (_allowed('send_notifications')) ...[
            const SizedBox(height: 12),
            _actionCard('OFFICIAL NOTIFICATION', 'Sends an in-app notification and writes an audit record.',
              Icons.notifications_active,
              [
                _field(_notificationZoonlId, 'Target ZOONL ID', number: true),
                _field(_notificationTitle, 'Notification title'),
                _field(_notificationMessage, 'Notification message', lines: 3),
              ],
              () {
                if (_notificationZoonlId.text.trim().isEmpty || _notificationTitle.text.trim().length < 2 || _notificationMessage.text.trim().length < 2) {
                  setState(() => _status = 'Complete target ID, title and message.');
                  return;
                }
                _run('Notification', 'admin_send_official_notification', {
                  'p_target_zoonl_id': _notificationZoonlId.text.trim(),
                  'p_title': _notificationTitle.text.trim(),
                  'p_body': _notificationMessage.text.trim(),
                  'p_type': 'official_message',
                });
              }),
          ],
          if (_allowed('manage_rooms')) ...[
            const SizedBox(height: 12),
            _actionCard('LIVE CHAT MODERATION', 'Mutes a member currently inside the specified live room.',
              Icons.volume_off,
              [
                _field(_roomId, 'Live room UUID'),
                _field(_moderationZoonlId, 'Target ZOONL ID', number: true),
                _field(_duration, 'Mute duration in minutes', number: true),
                _field(_reason, 'Moderation reason'),
              ],
              () {
                final minutes = int.tryParse(_duration.text.trim());
                if (_roomId.text.trim().isEmpty || _moderationZoonlId.text.trim().isEmpty ||
                    minutes == null || minutes < 1 || _reason.text.trim().length < 4) {
                  setState(() => _status = 'Enter room ID, target ID, valid duration and reason.');
                  return;
                }
                _run('Chat moderation', 'admin_mute_room_chat_user', {
                  'p_room_id': _roomId.text.trim(),
                  'p_target_zoonl_id': _moderationZoonlId.text.trim(),
                  'p_duration_minutes': minutes,
                  'p_reason': _reason.text.trim(),
                });
              }),
          ],
          if (_allowed('review_hosts'))
            _portalCard('HOST REVIEW', 'Host review is restricted to the Owner review queue until the Admin review workflow is fully wired and tested.', Icons.fact_check),
          if (_allowed('view_reports'))
            _portalCard('REPORTS', 'Report review access is not yet exposed in this Admin screen. The database review function remains permission-checked.', Icons.analytics),
          if (_status != null)
            Padding(padding: const EdgeInsets.only(top: 12),
              child: SelectableText(_status!, style: const TextStyle(color: _teal, fontSize: 12))),
          if (_busy) const Padding(padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator(color: _gold))),
          const SizedBox(height: 12),
          _portalCard('SECURITY RULE',
            'Admins cannot grant permissions, issue Owner identity, change Owner settings or exceed Owner-granted limits. Every action is checked by its database RPC.',
            Icons.shield),
        ],
      )),
    ]);
  }
}

class AgencyApplicationReviewScreen extends StatefulWidget {
  final Map<String, dynamic> application;
  const AgencyApplicationReviewScreen({super.key, required this.application});

  @override
  State<AgencyApplicationReviewScreen> createState() => _AgencyApplicationReviewScreenState();
}

class _AgencyApplicationReviewScreenState extends State<AgencyApplicationReviewScreen> {
  final TextEditingController _note = TextEditingController();
  bool _busy = false;
  String? _receiptUrl;
  String? _message;
  String? _agencyCode;

  Map<String, dynamic> get app => widget.application;
  String get applicationId => app['id'].toString();

  @override
  void initState() {
    super.initState();
    _loadReceipt();
  }

  Future<void> _loadReceipt() async {
    final path = app['deposit_receipt_path']?.toString();
    if (path == null || path.isEmpty) return;
    try {
      final url = await Backend.client.storage
          .from('agency-documents-private')
          .createSignedUrl(path, 3600);
      if (mounted) setState(() => _receiptUrl = url);
    } catch (error) {
      if (mounted) setState(() => _message = 'Receipt preview unavailable: $error');
    }
  }

  Future<void> _setDeposit(String status) async {
    setState(() { _busy = true; _message = null; });
    try {
      await Backend.client.rpc(
        'owner_set_agency_deposit_status',
        params: <String, dynamic>{
          'p_application_id': applicationId,
          'p_deposit_status': status,
          'p_review_note': _note.text.trim(),
        },
      );
      if (mounted) setState(() => _message = 'Deposit status set to $status.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String decision) async {
    setState(() { _busy = true; _message = null; });
    try {
      final result = await Backend.client.rpc(
        'owner_review_agency_application',
        params: <String, dynamic>{
          'p_application_id': applicationId,
          'p_decision': decision,
          'p_review_note': _note.text.trim(),
        },
      );
      if (mounted) {
        setState(() {
          _agencyCode = result is Map ? result['agency_code']?.toString() : null;
          _message = decision == 'approved'
              ? 'Agency approved. Official code: ${_agencyCode ?? 'pending'}'
              : 'Application rejected.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final depositStatus = (app['deposit_status'] ?? 'pending').toString();
    final applicationStatus = (app['application_status'] ?? 'pending').toString();
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(title: const Text('Review Agency Application')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _portalCard(
          (app['proposed_name'] ?? 'Agency').toString(),
          'Type: ${app['agency_type']} • Deposit: USD ${app['deposit_amount']} • Application: $applicationStatus • Deposit status: $depositStatus',
          Icons.business,
        ),
        const SizedBox(height: 10),
        Text('Contact: ${app['contact_details']}', style: const TextStyle(color: _muted)),
        Text('Deposit reference: ${app['deposit_reference'] ?? 'Not supplied'}',
            style: const TextStyle(color: _muted)),
        if (_receiptUrl != null) ...[
          const SizedBox(height: 12),
          const Text('Private deposit receipt', style: TextStyle(color: _gold, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(_receiptUrl!, height: 220, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Text('Receipt preview could not be rendered.', style: TextStyle(color: _muted))),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Owner review note'),
        ),
        const SizedBox(height: 12),
        if (applicationStatus == 'pending') ...[
          if (depositStatus == 'pending')
            FilledButton(
              onPressed: _busy ? null : () => _setDeposit('verified'),
              child: const Text('VERIFY USD 300 DEPOSIT'),
            ),
          if (depositStatus != 'rejected')
            OutlinedButton(
              onPressed: _busy ? null : () => _setDeposit('rejected'),
              child: const Text('REJECT DEPOSIT RECEIPT'),
            ),
          if (depositStatus == 'verified')
            FilledButton(
              onPressed: _busy ? null : () => _review('approved'),
              child: const Text('APPROVE & ISSUE AGENCY CODE'),
            ),
          OutlinedButton(
            onPressed: _busy ? null : () => _review('rejected'),
            child: const Text('REJECT APPLICATION'),
          ),
        ],
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_message!, style: const TextStyle(color: _teal)),
          ),
        if (_busy) const Padding(
          padding: EdgeInsets.all(12),
          child: Center(child: CircularProgressIndicator(color: _gold)),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('BACK TO AGENCY RECORDS'),
        ),
      ]),
    );
  }
}

class AgencyApplicationFormScreen extends StatefulWidget {
  const AgencyApplicationFormScreen({super.key});
  @override
  State<AgencyApplicationFormScreen> createState() => _AgencyApplicationFormScreenState();
}

class _AgencyApplicationFormScreenState extends State<AgencyApplicationFormScreen> {
  final SupabaseClient _db = Backend.client;
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _whatsapp = TextEditingController();
  final TextEditingController _country = TextEditingController();
  final TextEditingController _depositReference = TextEditingController();
  String _agencyType = 'streamer';
  XFile? _receipt;
  bool _uploading = false;
  bool _submitting = false;
  bool _checkingEligibility = true;
  bool _adultVerified = false;
  String? _eligibilityError;
  String? _receiptPath;
  String? _error;

  @override
  void initState() {
    super.initState();
    _checkAdultVerification();
  }

  Future<void> _checkAdultVerification() async {
    final userId = _db.auth.currentUser?.id;
    if (userId == null) {
      if (mounted) setState(() {
        _checkingEligibility = false;
        _eligibilityError = 'Please sign in first.';
      });
      return;
    }
    try {
      final now = DateTime.now();
      final cutoff = DateTime(now.year - 18, now.month, now.day);
      final cutoffText = cutoff.year.toString().padLeft(4, '0') + '-' + cutoff.month.toString().padLeft(2, '0') + '-' + cutoff.day.toString().padLeft(2, '0');
      final rows = await _db.from('host_verification_submissions')
          .select('id')
          .eq('user_id', userId)
          .eq('verification_status', 'approved')
          .lte('date_of_birth', cutoffText)
          .limit(1);
      if (mounted) setState(() {
        _adultVerified = (rows as List).isNotEmpty;
        _checkingEligibility = false;
      });
    } catch (error) {
      if (mounted) setState(() {
        _adultVerified = false;
        _checkingEligibility = false;
        _eligibilityError = 'Adult verification status could not be confirmed: $error';
      });
    }
  }

  Future<void> _pickReceipt() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
      );
      if (file == null) return;
      setState(() { _receipt = file; _receiptPath = null; _error = null; });
    } catch (error) {
      setState(() => _error = 'Receipt image could not be selected: $error');
    }
  }

  Future<void> _uploadReceipt() async {
    final file = _receipt;
    final userId = _db.auth.currentUser?.id;
    if (file == null || userId == null) return;
    setState(() { _uploading = true; _error = null; });
    try {
      final path = '$userId/agency-receipts/${DateTime.now().microsecondsSinceEpoch}.jpg';
      await _db.storage.from('agency-documents-private').upload(
        path,
        File(file.path),
        fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false),
      );
      if (mounted) setState(() => _receiptPath = path);
    } catch (error) {
      if (mounted) setState(() => _error = 'Receipt upload failed: $error');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _submit() async {
    if (!_adultVerified) {
      setState(() => _error = 'Approved adult verification (18+) is required before an agency application.');
      return;
    }
    if (_name.text.trim().isEmpty ||
        _email.text.trim().isEmpty ||
        _phone.text.trim().isEmpty ||
        _depositReference.text.trim().isEmpty ||
        _receiptPath == null) {
      setState(() => _error = 'Complete the contact details and upload the \$300 deposit receipt.');
      return;
    }
    setState(() { _submitting = true; _error = null; });
    try {
      await _db.rpc(
        'submit_agency_application',
        params: <String, dynamic>{
          'p_proposed_name': _name.text.trim(),
          'p_agency_type': _agencyType,
          'p_contact_details': <String, dynamic>{
            'email': _email.text.trim(),
            'phone': _phone.text.trim(),
            'whatsapp': _whatsapp.text.trim(),
            'country': _country.text.trim(),
          },
          'p_deposit_reference': _depositReference.text.trim(),
          'p_deposit_receipt_path': _receiptPath,
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Agency application submitted for Owner review.')),
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _whatsapp.dispose();
    _country.dispose();
    _depositReference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _bg,
    appBar: AppBar(title: const Text('Agency Application')),
    body: _checkingEligibility
        ? const Center(child: CircularProgressIndicator(color: _gold))
        : !_adultVerified
            ? ListView(padding: const EdgeInsets.all(18), children: [
                const SizedBox(height: 60),
                _portalCard(
                  'ADULT VERIFICATION REQUIRED',
                  'Agency applications include a USD 300 deposit and are available only to applicants with approved identity verification confirming age 18 or older. If you are under 18, do not submit identity documents, deposit receipts or payments.',
                  Icons.lock_outline,
                ),
                if (_eligibilityError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_eligibilityError!, style: const TextStyle(color: Color(0xFFE47777))),
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _checkAdultVerification,
                  icon: const Icon(Icons.refresh),
                  label: const Text('CHECK ELIGIBILITY'),
                ),
              ])
            : ListView(padding: const EdgeInsets.all(16), children: [
      _portalCard('AGENCY DEPOSIT', 'Required deposit: USD 300. Upload the receipt for manual verification. This form does not charge a card or process a payment.', Icons.receipt_long),
      const SizedBox(height: 12),
      TextField(controller: _name, decoration: const InputDecoration(labelText: 'Proposed agency name')),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        value: _agencyType,
        decoration: const InputDecoration(labelText: 'Agency type'),
        items: const [
          DropdownMenuItem(value: 'streamer', child: Text('Streamer Agency')),
          DropdownMenuItem(value: 'topup', child: Text('Top-up Agency')),
          DropdownMenuItem(value: 'both', child: Text('Both')),
        ],
        onChanged: (value) => setState(() => _agencyType = value ?? 'streamer'),
      ),
      const SizedBox(height: 8),
      TextField(controller: _email, keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(labelText: 'Contact email')),
      const SizedBox(height: 8),
      TextField(controller: _phone, keyboardType: TextInputType.phone,
        decoration: const InputDecoration(labelText: 'Contact mobile number')),
      const SizedBox(height: 8),
      TextField(controller: _whatsapp, keyboardType: TextInputType.phone,
        decoration: const InputDecoration(labelText: 'WhatsApp number')),
      const SizedBox(height: 8),
      TextField(controller: _country,
        decoration: const InputDecoration(labelText: 'Agency country')),
      const SizedBox(height: 8),
      TextField(controller: _depositReference,
        decoration: const InputDecoration(labelText: 'Deposit reference')),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: _uploading ? null : _pickReceipt,
        icon: const Icon(Icons.image),
        label: Text(_receipt == null ? 'SELECT DEPOSIT RECEIPT' : 'RECEIPT SELECTED'),
      ),
      if (_receipt != null)
        Text(_receiptPath == null ? 'Selected: ${_receipt!.name}' : 'Receipt securely uploaded.',
          style: const TextStyle(color: _teal, fontSize: 11)),
      if (_receipt != null && _receiptPath == null)
        FilledButton(
          onPressed: _uploading ? null : _uploadReceipt,
          child: Text(_uploading ? 'Uploading...' : 'UPLOAD RECEIPT SECURELY'),
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(_error!, style: const TextStyle(color: Color(0xFFE47777))),
        ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _submitting || _uploading ? null : _submit,
        icon: const Icon(Icons.send),
        label: Text(_submitting ? 'Submitting...' : 'SUBMIT FOR OWNER REVIEW'),
      ),
    ]),
  );
}

class AgencyPortalScreen extends StatefulWidget {
  const AgencyPortalScreen({super.key});
  @override
  State<AgencyPortalScreen> createState() => _AgencyPortalScreenState();
}

class _AgencyPortalScreenState extends State<AgencyPortalScreen> {
  bool loading = true;
  String? error;
  Map<String, dynamic> dashboard = {};
  List<Map<String, dynamic>> applications = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      final raw = await Backend.client.rpc('get_my_agency_dashboard');
      final apps = await Backend.client.from('agency_applications')
          .select('id,proposed_name,agency_type,application_status,deposit_status,deposit_amount,created_at,review_note')
          .eq('applicant_id', Backend.currentUserId!)
          .order('created_at', ascending: false);
      if (!mounted) return;
      setState(() {
        dashboard = raw is Map ? Map<String, dynamic>.from(raw) : {};
        applications = (apps as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { error = e.toString(); loading = false; });
    }
  }

  Future<void> _openAgencyApplication() async {
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const AgencyApplicationFormScreen()),
    );
    if (submitted == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final agencies = (dashboard['agencies'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final members = (dashboard['members'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map)).toList();

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: const Text('Agency & Creator Portal'),
        actions: [IconButton(onPressed: loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: _gold))
          : ListView(padding: const EdgeInsets.all(16), children: [
              _portalHeader('OFFICIAL AGENCY CENTER', 'STREAMER • TOP-UP • COMBINED AGENCY', Icons.business_center),
              const SizedBox(height: 12),
              _portalCard('YOUR AGENCY WORKSPACE', 'This portal shows agencies approved for your account, linked streamer roster, registration status and official contact details assigned by the Owner.', Icons.business),
              if (error != null)
                Padding(padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text('Dashboard load failed: $error', style: const TextStyle(color: Color(0xFFE47777)))),
              if (agencies.isNotEmpty) ...[
                Row(children: [
                  Expanded(child: _agencyMetric('AGENCIES', agencies.length.toString(), Icons.business)),
                  const SizedBox(width: 8),
                  Expanded(child: _agencyMetric('STREAMERS', members.length.toString(), Icons.people_alt)),
                ]),
                const SizedBox(height: 8),
                const SizedBox(height: 12),
                for (final agency in agencies) ...[
                  _portalCard(
                    (agency['agency_name'] ?? 'Agency').toString(),
                    'Owner ZOONL ID: ' + (agency['agency_zoonl_id'] ?? 'Not linked').toString() +
                    ' • Agency Code: ' + (agency['agency_code'] ?? 'Pending').toString() +
                    '\nType: ' + (agency['agency_type'] ?? 'streamer').toString().toUpperCase() +
                    ' • Status: ' + (agency['agency_status'] ?? 'pending').toString() +
                    '\nApproved streamers: ' + (agency['member_count'] ?? 0).toString(),
                    Icons.verified,
                  ),
                  if ((agency['official_topup_number'] ?? '').toString().isNotEmpty)
                    _portalCard('OFFICIAL TOP-UP CONTACT',
                      'Number: ' + agency['official_topup_number'].toString() +
                      '\nWhatsApp: ' + (agency['official_whatsapp_number'] ?? 'Not configured').toString(),
                      Icons.phone_android),
                  if (agency['contact_details'] is Map)
                    _portalCard('REGISTERED AGENCY CONTACT',
                      'Country: ' + (((agency['contact_details'] as Map?)?['country'] ?? agency['country'] ?? 'Not supplied').toString()) +
                      '\nEmail: ' + (((agency['contact_details'] as Map?)?['email'] ?? 'Not supplied').toString()) +
                      '\nPhone: ' + (((agency['contact_details'] as Map?)?['phone'] ?? 'Not supplied').toString()) +
                      '\nWhatsApp: ' + (((agency['contact_details'] as Map?)?['whatsapp'] ?? 'Not supplied').toString()),
                      Icons.contact_phone),
                ],
                const SizedBox(height: 8),
                const Text('REGISTERED STREAMERS', style: TextStyle(color: _gold, fontWeight: FontWeight.w800)),
                if (members.isEmpty)
                  const Padding(padding: EdgeInsets.all(12), child: Text('No streamer registrations are linked to this agency yet.', style: TextStyle(color: _muted)))
                else
                  for (final member in members)
                    Card(color: _panel, child: ListTile(
                      leading: const Icon(Icons.person, color: _gold),
                      title: Text((member['display_name'] ?? 'ZOONL Streamer').toString(), style: const TextStyle(color: Colors.white)),
                      subtitle: Text(
                        'ZOONL ID: ' + (member['zoonl_id'] ?? 'Not assigned').toString() +
                        ' • ' + (member['member_role'] ?? 'streamer').toString() +
                        '\nStatus: ' + (member['member_status'] ?? 'pending').toString(),
                        style: const TextStyle(color: _muted, fontSize: 10),
                      ),
                    )),
              ] else
                _portalCard('NO APPROVED AGENCY LINKED', 'Your application status is shown below. The full Agency Portal activates after Owner approval and official agency code issuance.', Icons.info_outline),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _openAgencyApplication,
                icon: const Icon(Icons.add_business),
                label: const Text('START AGENCY APPLICATION'),
              ),
              const SizedBox(height: 12),
              const Text('YOUR AGENCY APPLICATION HISTORY', style: TextStyle(color: _gold, fontWeight: FontWeight.w800)),
              if (applications.isEmpty)
                const Padding(padding: EdgeInsets.all(12), child: Text('No agency applications submitted.', style: TextStyle(color: _muted)))
              else
                for (final app in applications)
                  Card(color: _panel, child: ListTile(
                    leading: const Icon(Icons.assignment_outlined, color: _gold),
                    title: Text((app['proposed_name'] ?? 'Agency application').toString(), style: const TextStyle(color: Colors.white)),
                    subtitle: Text(
                      'Type: ' + (app['agency_type'] ?? '').toString() +
                      ' • Deposit: USD ' + (app['deposit_amount'] ?? 300).toString() +
                      '\nApplication: ' + (app['application_status'] ?? 'pending').toString() +
                      ' • Deposit: ' + (app['deposit_status'] ?? 'pending').toString(),
                      style: const TextStyle(color: _muted, fontSize: 10),
                    ),
                  )),
            ]),
    );
  }

  Widget _agencyMetric(String label, String value, IconData icon) => Container(
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(13), border: Border.all(color: const Color(0xFF1C5967))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: _gold, size: 20),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
      Text(label, style: const TextStyle(color: _muted, fontSize: 9)),
    ]),
  );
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
    gradient: const LinearGradient(colors: [Color(0xFF293B49), _panel, _bg]),
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: _gold.withOpacity(.55)),
  ),
  child: Row(children: [
    Container(width: 48, height: 48, decoration: BoxDecoration(color: _gold.withOpacity(.14), borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: _gold, size: 26)),
    const SizedBox(width: 13),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: _gold, fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: .8)),
      const SizedBox(height: 4),
      Text(subtitle, style: const TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w700)),
    ])),
    const Icon(Icons.verified, color: _teal),
  ]),
);

Widget _portalCard(String title, String body, IconData icon) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(15),
  decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFF1C5967))),
  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: _gold, size: 24),
    const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: _gold, fontSize: 12, fontWeight: FontWeight.w800)),
      const SizedBox(height: 5),
      Text(body, style: const TextStyle(color: _muted, fontSize: 11, height: 1.45)),
    ])),
  ]),
);
).hasMatch(id)) {
      setState(() => adminMessage = 'Enter a numeric ZOONL ID.');
      return;
    }
    final maxCoins = int.tryParse(adminMaxCoins.text.trim()) ?? 0;
    final dailyCoins = int.tryParse(adminDailyCoins.text.trim()) ?? 0;
    if (action != 'revoke' && adminGrant['manage_topups'] == true &&
        (maxCoins <= 0 || dailyCoins < maxCoins)) {
      setState(() => adminMessage = 'Top-up daily limit must be at least the positive per-transaction limit.');
      return;
    }
    setState(() { adminBusy = true; adminMessage = null; });
    try {
      final result = await Backend.client.rpc('owner_manage_official_admin', params: {
        'p_zoonl_id': id,
        'p_action': action,
        'p_permissions': Map<String, bool>.from(adminGrant),
        'p_max_coins_per_transaction': adminGrant['manage_topups'] == true ? maxCoins : 0,
        'p_daily_coin_limit': adminGrant['manage_topups'] == true ? dailyCoins : 0,
      });
      if (!mounted) return;
      setState(() => adminMessage = 'Admin $action successful: $result');
      await _loadRecords();
    } catch (error) {
      if (mounted) setState(() => adminMessage = 'Admin $action failed: $error');
    } finally {
      if (mounted) setState(() => adminBusy = false);
    }
  }

  Widget _adminManagementControls() => Card(
    color: _panel,
    margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('OFFICIAL ADMIN MANAGEMENT',
          style: TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 12)),
        const SizedBox(height: 5),
        const Text('Create, update or revoke an Admin. Supabase verifies Owner authority and saves the official Admin ID.',
          style: TextStyle(color: _muted, fontSize: 11)),
        TextField(controller: adminZoonlId, keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'User ZOONL ID')),
        const SizedBox(height: 8),
        const Text('Grant permissions', style: TextStyle(color: _gold, fontWeight: FontWeight.w700)),
        for (final entry in adminGrant.entries)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: entry.value,
            activeColor: _gold,
            title: Text(entry.key.replaceAll('_', ' ').toUpperCase(),
              style: const TextStyle(color: Colors.white, fontSize: 11)),
            onChanged: adminBusy ? null : (value) => setState(() => adminGrant[entry.key] = value ?? false),
          ),
        if (adminGrant['manage_topups'] == true) ...[
          TextField(controller: adminMaxCoins, keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Maximum coins per transaction')),
          TextField(controller: adminDailyCoins, keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Daily coin limit')),
        ],
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(onPressed: adminBusy ? null : () => _manageAdmin('create'),
            child: const Text('CREATE ADMIN')),
          OutlinedButton(onPressed: adminBusy ? null : () => _manageAdmin('update'),
            child: const Text('UPDATE PERMISSIONS')),
          TextButton(onPressed: adminBusy ? null : () => _manageAdmin('revoke'),
            child: const Text('REVOKE ADMIN')),
        ]),
        if (adminBusy) const LinearProgressIndicator(color: _gold),
        if (adminMessage != null)
          SelectableText(adminMessage!, style: const TextStyle(color: _teal, fontSize: 11)),
      ]),
    ),
  );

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
              labelStyle: TextStyle(color: selected == i ? _gold : _muted, fontSize: 11, fontWeight: FontWeight.w700),
              side: BorderSide(color: selected == i ? _gold : const Color(0xFF1C5967)),
            ),
          ),
        ),
      ),
      Expanded(child: selected == 0 ? _overview() : _records()),
    ]);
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
        onPressed: () => _select(5),
        icon: const Icon(Icons.account_balance_wallet),
        label: const Text('OPEN WALLET & TOP-UP RECORDS'),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: () => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const EventControlScreen(),
          ),
        ),
        icon: const Icon(Icons.event_available),
        label: const Text('OPEN LIVE EVENT & REWARD CONTROL'),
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
            decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFF1C5967))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(items[i].$3, color: _gold, size: 23),
              const SizedBox(height: 7),
              Text(items[i].$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
              Text(items[i].$2, style: const TextStyle(color: _muted, fontSize: 10)),
            ]),
          ),
        ),
    ],
  );

  Future<void> _openAgencyReview(Map<String, dynamic> row) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AgencyApplicationReviewScreen(application: row),
      ),
    );
    if (changed == true) _loadRecords();
  }

  Future<void> _setLiveChatModerator(bool allowed) async {
    final zoonlId = moderatorZoonlId.text.trim();
    if (zoonlId.isEmpty || moderatorBusy) return;
    setState(() => moderatorBusy = true);
    try {
      await Backend.client.rpc('owner_set_live_chat_moderator', params: {
        'p_target_zoonl_id': zoonlId,
        'p_is_allowed': allowed,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(allowed
            ? 'Live chat moderation granted to ZOONL ID $zoonlId.'
            : 'Live chat moderation revoked from ZOONL ID $zoonlId.'),
      ));
      moderatorZoonlId.clear();
      await _loadRecords();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Permission update failed: $error')),
      );
    } finally {
      if (mounted) setState(() => moderatorBusy = false);
    }
  }

  Widget _liveChatModeratorControls() => Card(
    color: _panel,
    margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: _gold.withOpacity(.35)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.volume_off, color: _gold, size: 20),
          SizedBox(width: 8),
          Text('LIVE CHAT MODERATOR ACCESS',
            style: TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 12)),
        ]),
        const SizedBox(height: 6),
        const Text('Enter the Admin user’s numeric ZOONL ID. This permission only allows room chat mute / unmute.',
          style: TextStyle(color: _muted, fontSize: 11)),
        const SizedBox(height: 10),
        TextField(
          controller: moderatorZoonlId,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Admin ZOONL ID',
            prefixIcon: Icon(Icons.badge_outlined),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: moderatorBusy ? null : () => _setLiveChatModerator(true),
            icon: const Icon(Icons.verified_user),
            label: const Text('GRANT MUTE ACCESS'),
          ),
          OutlinedButton.icon(
            onPressed: moderatorBusy ? null : () => _setLiveChatModerator(false),
            icon: const Icon(Icons.remove_moderator),
            label: const Text('REVOKE'),
          ),
        ]),
        if (moderatorBusy) const Padding(
          padding: EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(color: _gold),
        ),
      ]),
    ),
  );

  Widget _records() {
    final filtered = records.where((row) => row.toString().toLowerCase().contains(search.text.toLowerCase())).toList();
    return Column(children: [
      if (selected == 1) _liveChatModeratorControls(),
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
                  final title = row['display_name'] ?? row['agency_name'] ?? row['name'] ?? row['id'] ?? 'Database record';
                  return Card(
                    color: _panel,
                    child: ListTile(
                      leading: const Icon(Icons.storage_outlined, color: _gold),
                      title: Text(title.toString(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      subtitle: Text(row.entries.take(5).map((e) => '${e.key}: ${e.value}').join(' • '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 10)),
                      trailing: selected == 2
                          ? IconButton(
                              tooltip: 'Review application',
                              onPressed: () => _openAgencyReview(row),
                              icon: const Icon(Icons.fact_check, color: _gold),
                            )
                          : const Icon(Icons.chevron_right, color: _gold),
                      onTap: selected == 2
                          ? () => _openAgencyReview(row)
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

class AdminOperationsPortalScreen extends StatefulWidget {
  final Map<String, bool> permissions;
  final String? officialAdminId;
  const AdminOperationsPortalScreen({super.key, required this.permissions, required this.officialAdminId});

  @override
  State<AdminOperationsPortalScreen> createState() => _AdminOperationsPortalScreenState();
}

class _AdminOperationsPortalScreenState extends State<AdminOperationsPortalScreen> {
  final _topupZoonlId = TextEditingController();
  final _warningZoonlId = TextEditingController();
  final _notificationZoonlId = TextEditingController();
  final _moderationZoonlId = TextEditingController();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _warningTitle = TextEditingController();
  final _warningMessage = TextEditingController();
  final _notificationTitle = TextEditingController();
  final _notificationMessage = TextEditingController();
  final _roomId = TextEditingController();
  final _duration = TextEditingController(text: '10');
  final _reason = TextEditingController();
  bool _busy = false;
  String? _status;

  bool _allowed(String key) => widget.permissions[key] == true;

  @override
  void dispose() {
    _topupZoonlId.dispose();
    _warningZoonlId.dispose();
    _notificationZoonlId.dispose();
    _moderationZoonlId.dispose();
    _amount.dispose();
    _description.dispose();
    _warningTitle.dispose();
    _warningMessage.dispose();
    _notificationTitle.dispose();
    _notificationMessage.dispose();
    _roomId.dispose();
    _duration.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run(String label, String rpc, Map<String, dynamic> params) async {
    if (_busy) return;
    setState(() { _busy = true; _status = null; });
    try {
      final result = await Backend.client.rpc(rpc, params: params);
      if (!mounted) return;
      setState(() => _status = '$label successful: $result');
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = '$label failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController controller, String label, {bool number = false, int lines = 1}) =>
    Padding(
      padding: const EdgeInsets.only(top: 9),
      child: TextField(
        controller: controller,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        maxLines: lines,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(labelText: label, filled: true, fillColor: _bg),
      ),
    );

  Widget _actionCard(String title, String detail, IconData icon, List<Widget> fields, VoidCallback action) =>
    Card(
      color: _panel,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, color: _gold),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: const TextStyle(color: _gold, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 5),
          Text(detail, style: const TextStyle(color: _muted, fontSize: 11)),
          ...fields,
          const SizedBox(height: 10),
          FilledButton(onPressed: _busy ? null : action, child: const Text('SUBMIT SECURELY')),
        ]),
      ),
    );

  @override
  Widget build(BuildContext context) {
    final granted = widget.permissions.entries.where((e) => e.value).toList();
    final canDoAnything = granted.isNotEmpty;
    return Column(children: [
      _portalHeader('ADMIN OPERATIONS PORTAL',
        'OFFICIAL ID: ${widget.officialAdminId ?? 'PENDING'} • OWNER-GRANTED PERMISSIONS',
        Icons.admin_panel_settings),
      Expanded(child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _portalCard('YOUR ACCESS SCOPE',
            canDoAnything
              ? 'Only server-confirmed permissions are enabled below. Every action is checked again by Supabase.'
              : 'Your Admin badge is active, but the Owner has not granted operational permissions. All actions remain locked.',
            Icons.verified_user),
          const SizedBox(height: 12),
          for (final item in granted)
            Card(color: _panel, child: ListTile(
              leading: const Icon(Icons.check_circle_outline, color: _teal),
              title: Text(item.key.replaceAll('_', ' ').toUpperCase(),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              subtitle: const Text('Permission verified by Supabase',
                style: TextStyle(color: _muted, fontSize: 11)),
              trailing: const Icon(Icons.lock_open, color: _teal),
            )),
          if (_allowed('manage_topups')) ...[
            const SizedBox(height: 12),
            _actionCard('USER TOP-UP', 'Server enforces the Owner-granted per-transaction and daily limits.',
              Icons.account_balance_wallet,
              [
                _field(_topupZoonlId, 'Target ZOONL ID', number: true),
                _field(_amount, 'Coins to add', number: true),
                _field(_description, 'Transaction description'),
              ],
              () {
                final amount = int.tryParse(_amount.text.trim());
                if (_topupZoonlId.text.trim().isEmpty || amount == null || amount <= 0) {
                  setState(() => _status = 'Enter a valid ZOONL ID and positive coin amount.');
                  return;
                }
                _run('Top-up', 'add_zoonl_coins', {
                  'p_zoonl_id': _topupZoonlId.text.trim(),
                  'p_amount': amount,
                  'p_description': _description.text.trim(),
                });
              }),
          ],
          if (_allowed('manage_users')) ...[
            const SizedBox(height: 12),
            _actionCard('SEND OFFICIAL WARNING', 'Sends a recorded warning to the selected ZOONL account.',
              Icons.warning_amber,
              [
                _field(_warningZoonlId, 'Target ZOONL ID', number: true),
                _field(_warningTitle, 'Warning title'),
                _field(_warningMessage, 'Warning message', lines: 3),
              ],
              () {
                if (_warningZoonlId.text.trim().isEmpty || _warningTitle.text.trim().length < 2 || _warningMessage.text.trim().length < 5) {
                  setState(() => _status = 'Complete target ID, title and warning message.');
                  return;
                }
                _run('Warning', 'admin_warn_user', {
                  'p_target_zoonl_id': _warningZoonlId.text.trim(),
                  'p_title': _warningTitle.text.trim(),
                  'p_warning_message': _warningMessage.text.trim(),
                });
              }),
          ],
          if (_allowed('send_notifications')) ...[
            const SizedBox(height: 12),
            _actionCard('OFFICIAL NOTIFICATION', 'Sends an in-app notification and writes an audit record.',
              Icons.notifications_active,
              [
                _field(_notificationZoonlId, 'Target ZOONL ID', number: true),
                _field(_notificationTitle, 'Notification title'),
                _field(_notificationMessage, 'Notification message', lines: 3),
              ],
              () {
                if (_notificationZoonlId.text.trim().isEmpty || _notificationTitle.text.trim().length < 2 || _notificationMessage.text.trim().length < 2) {
                  setState(() => _status = 'Complete target ID, title and message.');
                  return;
                }
                _run('Notification', 'admin_send_official_notification', {
                  'p_target_zoonl_id': _notificationZoonlId.text.trim(),
                  'p_title': _notificationTitle.text.trim(),
                  'p_body': _notificationMessage.text.trim(),
                  'p_type': 'official_message',
                });
              }),
          ],
          if (_allowed('manage_rooms')) ...[
            const SizedBox(height: 12),
            _actionCard('LIVE CHAT MODERATION', 'Mutes a member currently inside the specified live room.',
              Icons.volume_off,
              [
                _field(_roomId, 'Live room UUID'),
                _field(_moderationZoonlId, 'Target ZOONL ID', number: true),
                _field(_duration, 'Mute duration in minutes', number: true),
                _field(_reason, 'Moderation reason'),
              ],
              () {
                final minutes = int.tryParse(_duration.text.trim());
                if (_roomId.text.trim().isEmpty || _moderationZoonlId.text.trim().isEmpty ||
                    minutes == null || minutes < 1 || _reason.text.trim().length < 4) {
                  setState(() => _status = 'Enter room ID, target ID, valid duration and reason.');
                  return;
                }
                _run('Chat moderation', 'admin_mute_room_chat_user', {
                  'p_room_id': _roomId.text.trim(),
                  'p_target_zoonl_id': _moderationZoonlId.text.trim(),
                  'p_duration_minutes': minutes,
                  'p_reason': _reason.text.trim(),
                });
              }),
          ],
          if (_allowed('review_hosts'))
            _portalCard('HOST REVIEW', 'Host review is restricted to the Owner review queue until the Admin review workflow is fully wired and tested.', Icons.fact_check),
          if (_allowed('view_reports'))
            _portalCard('REPORTS', 'Report review access is not yet exposed in this Admin screen. The database review function remains permission-checked.', Icons.analytics),
          if (_status != null)
            Padding(padding: const EdgeInsets.only(top: 12),
              child: SelectableText(_status!, style: const TextStyle(color: _teal, fontSize: 12))),
          if (_busy) const Padding(padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator(color: _gold))),
          const SizedBox(height: 12),
          _portalCard('SECURITY RULE',
            'Admins cannot grant permissions, issue Owner identity, change Owner settings or exceed Owner-granted limits. Every action is checked by its database RPC.',
            Icons.shield),
        ],
      )),
    ]);
  }
}

class AgencyApplicationReviewScreen extends StatefulWidget {
  final Map<String, dynamic> application;
  const AgencyApplicationReviewScreen({super.key, required this.application});

  @override
  State<AgencyApplicationReviewScreen> createState() => _AgencyApplicationReviewScreenState();
}

class _AgencyApplicationReviewScreenState extends State<AgencyApplicationReviewScreen> {
  final TextEditingController _note = TextEditingController();
  bool _busy = false;
  String? _receiptUrl;
  String? _message;
  String? _agencyCode;

  Map<String, dynamic> get app => widget.application;
  String get applicationId => app['id'].toString();

  @override
  void initState() {
    super.initState();
    _loadReceipt();
  }

  Future<void> _loadReceipt() async {
    final path = app['deposit_receipt_path']?.toString();
    if (path == null || path.isEmpty) return;
    try {
      final url = await Backend.client.storage
          .from('agency-documents-private')
          .createSignedUrl(path, 3600);
      if (mounted) setState(() => _receiptUrl = url);
    } catch (error) {
      if (mounted) setState(() => _message = 'Receipt preview unavailable: $error');
    }
  }

  Future<void> _setDeposit(String status) async {
    setState(() { _busy = true; _message = null; });
    try {
      await Backend.client.rpc(
        'owner_set_agency_deposit_status',
        params: <String, dynamic>{
          'p_application_id': applicationId,
          'p_deposit_status': status,
          'p_review_note': _note.text.trim(),
        },
      );
      if (mounted) setState(() => _message = 'Deposit status set to $status.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String decision) async {
    setState(() { _busy = true; _message = null; });
    try {
      final result = await Backend.client.rpc(
        'owner_review_agency_application',
        params: <String, dynamic>{
          'p_application_id': applicationId,
          'p_decision': decision,
          'p_review_note': _note.text.trim(),
        },
      );
      if (mounted) {
        setState(() {
          _agencyCode = result is Map ? result['agency_code']?.toString() : null;
          _message = decision == 'approved'
              ? 'Agency approved. Official code: ${_agencyCode ?? 'pending'}'
              : 'Application rejected.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final depositStatus = (app['deposit_status'] ?? 'pending').toString();
    final applicationStatus = (app['application_status'] ?? 'pending').toString();
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(title: const Text('Review Agency Application')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _portalCard(
          (app['proposed_name'] ?? 'Agency').toString(),
          'Type: ${app['agency_type']} • Deposit: USD ${app['deposit_amount']} • Application: $applicationStatus • Deposit status: $depositStatus',
          Icons.business,
        ),
        const SizedBox(height: 10),
        Text('Contact: ${app['contact_details']}', style: const TextStyle(color: _muted)),
        Text('Deposit reference: ${app['deposit_reference'] ?? 'Not supplied'}',
            style: const TextStyle(color: _muted)),
        if (_receiptUrl != null) ...[
          const SizedBox(height: 12),
          const Text('Private deposit receipt', style: TextStyle(color: _gold, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(_receiptUrl!, height: 220, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Text('Receipt preview could not be rendered.', style: TextStyle(color: _muted))),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Owner review note'),
        ),
        const SizedBox(height: 12),
        if (applicationStatus == 'pending') ...[
          if (depositStatus == 'pending')
            FilledButton(
              onPressed: _busy ? null : () => _setDeposit('verified'),
              child: const Text('VERIFY USD 300 DEPOSIT'),
            ),
          if (depositStatus != 'rejected')
            OutlinedButton(
              onPressed: _busy ? null : () => _setDeposit('rejected'),
              child: const Text('REJECT DEPOSIT RECEIPT'),
            ),
          if (depositStatus == 'verified')
            FilledButton(
              onPressed: _busy ? null : () => _review('approved'),
              child: const Text('APPROVE & ISSUE AGENCY CODE'),
            ),
          OutlinedButton(
            onPressed: _busy ? null : () => _review('rejected'),
            child: const Text('REJECT APPLICATION'),
          ),
        ],
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_message!, style: const TextStyle(color: _teal)),
          ),
        if (_busy) const Padding(
          padding: EdgeInsets.all(12),
          child: Center(child: CircularProgressIndicator(color: _gold)),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('BACK TO AGENCY RECORDS'),
        ),
      ]),
    );
  }
}

class AgencyApplicationFormScreen extends StatefulWidget {
  const AgencyApplicationFormScreen({super.key});
  @override
  State<AgencyApplicationFormScreen> createState() => _AgencyApplicationFormScreenState();
}

class _AgencyApplicationFormScreenState extends State<AgencyApplicationFormScreen> {
  final SupabaseClient _db = Backend.client;
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _whatsapp = TextEditingController();
  final TextEditingController _country = TextEditingController();
  final TextEditingController _depositReference = TextEditingController();
  String _agencyType = 'streamer';
  XFile? _receipt;
  bool _uploading = false;
  bool _submitting = false;
  bool _checkingEligibility = true;
  bool _adultVerified = false;
  String? _eligibilityError;
  String? _receiptPath;
  String? _error;

  @override
  void initState() {
    super.initState();
    _checkAdultVerification();
  }

  Future<void> _checkAdultVerification() async {
    final userId = _db.auth.currentUser?.id;
    if (userId == null) {
      if (mounted) setState(() {
        _checkingEligibility = false;
        _eligibilityError = 'Please sign in first.';
      });
      return;
    }
    try {
      final now = DateTime.now();
      final cutoff = DateTime(now.year - 18, now.month, now.day);
      final cutoffText = cutoff.year.toString().padLeft(4, '0') + '-' + cutoff.month.toString().padLeft(2, '0') + '-' + cutoff.day.toString().padLeft(2, '0');
      final rows = await _db.from('host_verification_submissions')
          .select('id')
          .eq('user_id', userId)
          .eq('verification_status', 'approved')
          .lte('date_of_birth', cutoffText)
          .limit(1);
      if (mounted) setState(() {
        _adultVerified = (rows as List).isNotEmpty;
        _checkingEligibility = false;
      });
    } catch (error) {
      if (mounted) setState(() {
        _adultVerified = false;
        _checkingEligibility = false;
        _eligibilityError = 'Adult verification status could not be confirmed: $error';
      });
    }
  }

  Future<void> _pickReceipt() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
      );
      if (file == null) return;
      setState(() { _receipt = file; _receiptPath = null; _error = null; });
    } catch (error) {
      setState(() => _error = 'Receipt image could not be selected: $error');
    }
  }

  Future<void> _uploadReceipt() async {
    final file = _receipt;
    final userId = _db.auth.currentUser?.id;
    if (file == null || userId == null) return;
    setState(() { _uploading = true; _error = null; });
    try {
      final path = '$userId/agency-receipts/${DateTime.now().microsecondsSinceEpoch}.jpg';
      await _db.storage.from('agency-documents-private').upload(
        path,
        File(file.path),
        fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false),
      );
      if (mounted) setState(() => _receiptPath = path);
    } catch (error) {
      if (mounted) setState(() => _error = 'Receipt upload failed: $error');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _submit() async {
    if (!_adultVerified) {
      setState(() => _error = 'Approved adult verification (18+) is required before an agency application.');
      return;
    }
    if (_name.text.trim().isEmpty ||
        _email.text.trim().isEmpty ||
        _phone.text.trim().isEmpty ||
        _depositReference.text.trim().isEmpty ||
        _receiptPath == null) {
      setState(() => _error = 'Complete the contact details and upload the \$300 deposit receipt.');
      return;
    }
    setState(() { _submitting = true; _error = null; });
    try {
      await _db.rpc(
        'submit_agency_application',
        params: <String, dynamic>{
          'p_proposed_name': _name.text.trim(),
          'p_agency_type': _agencyType,
          'p_contact_details': <String, dynamic>{
            'email': _email.text.trim(),
            'phone': _phone.text.trim(),
            'whatsapp': _whatsapp.text.trim(),
            'country': _country.text.trim(),
          },
          'p_deposit_reference': _depositReference.text.trim(),
          'p_deposit_receipt_path': _receiptPath,
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Agency application submitted for Owner review.')),
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _whatsapp.dispose();
    _country.dispose();
    _depositReference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _bg,
    appBar: AppBar(title: const Text('Agency Application')),
    body: _checkingEligibility
        ? const Center(child: CircularProgressIndicator(color: _gold))
        : !_adultVerified
            ? ListView(padding: const EdgeInsets.all(18), children: [
                const SizedBox(height: 60),
                _portalCard(
                  'ADULT VERIFICATION REQUIRED',
                  'Agency applications include a USD 300 deposit and are available only to applicants with approved identity verification confirming age 18 or older. If you are under 18, do not submit identity documents, deposit receipts or payments.',
                  Icons.lock_outline,
                ),
                if (_eligibilityError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_eligibilityError!, style: const TextStyle(color: Color(0xFFE47777))),
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _checkAdultVerification,
                  icon: const Icon(Icons.refresh),
                  label: const Text('CHECK ELIGIBILITY'),
                ),
              ])
            : ListView(padding: const EdgeInsets.all(16), children: [
      _portalCard('AGENCY DEPOSIT', 'Required deposit: USD 300. Upload the receipt for manual verification. This form does not charge a card or process a payment.', Icons.receipt_long),
      const SizedBox(height: 12),
      TextField(controller: _name, decoration: const InputDecoration(labelText: 'Proposed agency name')),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        value: _agencyType,
        decoration: const InputDecoration(labelText: 'Agency type'),
        items: const [
          DropdownMenuItem(value: 'streamer', child: Text('Streamer Agency')),
          DropdownMenuItem(value: 'topup', child: Text('Top-up Agency')),
          DropdownMenuItem(value: 'both', child: Text('Both')),
        ],
        onChanged: (value) => setState(() => _agencyType = value ?? 'streamer'),
      ),
      const SizedBox(height: 8),
      TextField(controller: _email, keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(labelText: 'Contact email')),
      const SizedBox(height: 8),
      TextField(controller: _phone, keyboardType: TextInputType.phone,
        decoration: const InputDecoration(labelText: 'Contact mobile number')),
      const SizedBox(height: 8),
      TextField(controller: _whatsapp, keyboardType: TextInputType.phone,
        decoration: const InputDecoration(labelText: 'WhatsApp number')),
      const SizedBox(height: 8),
      TextField(controller: _country,
        decoration: const InputDecoration(labelText: 'Agency country')),
      const SizedBox(height: 8),
      TextField(controller: _depositReference,
        decoration: const InputDecoration(labelText: 'Deposit reference')),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: _uploading ? null : _pickReceipt,
        icon: const Icon(Icons.image),
        label: Text(_receipt == null ? 'SELECT DEPOSIT RECEIPT' : 'RECEIPT SELECTED'),
      ),
      if (_receipt != null)
        Text(_receiptPath == null ? 'Selected: ${_receipt!.name}' : 'Receipt securely uploaded.',
          style: const TextStyle(color: _teal, fontSize: 11)),
      if (_receipt != null && _receiptPath == null)
        FilledButton(
          onPressed: _uploading ? null : _uploadReceipt,
          child: Text(_uploading ? 'Uploading...' : 'UPLOAD RECEIPT SECURELY'),
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(_error!, style: const TextStyle(color: Color(0xFFE47777))),
        ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _submitting || _uploading ? null : _submit,
        icon: const Icon(Icons.send),
        label: Text(_submitting ? 'Submitting...' : 'SUBMIT FOR OWNER REVIEW'),
      ),
    ]),
  );
}

class AgencyPortalScreen extends StatefulWidget {
  const AgencyPortalScreen({super.key});
  @override
  State<AgencyPortalScreen> createState() => _AgencyPortalScreenState();
}

class _AgencyPortalScreenState extends State<AgencyPortalScreen> {
  bool loading = true;
  String? error;
  Map<String, dynamic> dashboard = {};
  List<Map<String, dynamic>> applications = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      final raw = await Backend.client.rpc('get_my_agency_dashboard');
      final apps = await Backend.client.from('agency_applications')
          .select('id,proposed_name,agency_type,application_status,deposit_status,deposit_amount,created_at,review_note')
          .eq('applicant_id', Backend.currentUserId!)
          .order('created_at', ascending: false);
      if (!mounted) return;
      setState(() {
        dashboard = raw is Map ? Map<String, dynamic>.from(raw) : {};
        applications = (apps as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { error = e.toString(); loading = false; });
    }
  }

  Future<void> _openAgencyApplication() async {
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const AgencyApplicationFormScreen()),
    );
    if (submitted == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final agencies = (dashboard['agencies'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final members = (dashboard['members'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map)).toList();

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: const Text('Agency & Creator Portal'),
        actions: [IconButton(onPressed: loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: _gold))
          : ListView(padding: const EdgeInsets.all(16), children: [
              _portalHeader('OFFICIAL AGENCY CENTER', 'STREAMER • TOP-UP • COMBINED AGENCY', Icons.business_center),
              const SizedBox(height: 12),
              _portalCard('YOUR AGENCY WORKSPACE', 'This portal shows agencies approved for your account, linked streamer roster, registration status and official contact details assigned by the Owner.', Icons.business),
              if (error != null)
                Padding(padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text('Dashboard load failed: $error', style: const TextStyle(color: Color(0xFFE47777)))),
              if (agencies.isNotEmpty) ...[
                Row(children: [
                  Expanded(child: _agencyMetric('AGENCIES', agencies.length.toString(), Icons.business)),
                  const SizedBox(width: 8),
                  Expanded(child: _agencyMetric('STREAMERS', members.length.toString(), Icons.people_alt)),
                ]),
                const SizedBox(height: 8),
                const SizedBox(height: 12),
                for (final agency in agencies) ...[
                  _portalCard(
                    (agency['agency_name'] ?? 'Agency').toString(),
                    'Owner ZOONL ID: ' + (agency['agency_zoonl_id'] ?? 'Not linked').toString() +
                    ' • Agency Code: ' + (agency['agency_code'] ?? 'Pending').toString() +
                    '\nType: ' + (agency['agency_type'] ?? 'streamer').toString().toUpperCase() +
                    ' • Status: ' + (agency['agency_status'] ?? 'pending').toString() +
                    '\nApproved streamers: ' + (agency['member_count'] ?? 0).toString(),
                    Icons.verified,
                  ),
                  if ((agency['official_topup_number'] ?? '').toString().isNotEmpty)
                    _portalCard('OFFICIAL TOP-UP CONTACT',
                      'Number: ' + agency['official_topup_number'].toString() +
                      '\nWhatsApp: ' + (agency['official_whatsapp_number'] ?? 'Not configured').toString(),
                      Icons.phone_android),
                  if (agency['contact_details'] is Map)
                    _portalCard('REGISTERED AGENCY CONTACT',
                      'Country: ' + (((agency['contact_details'] as Map?)?['country'] ?? agency['country'] ?? 'Not supplied').toString()) +
                      '\nEmail: ' + (((agency['contact_details'] as Map?)?['email'] ?? 'Not supplied').toString()) +
                      '\nPhone: ' + (((agency['contact_details'] as Map?)?['phone'] ?? 'Not supplied').toString()) +
                      '\nWhatsApp: ' + (((agency['contact_details'] as Map?)?['whatsapp'] ?? 'Not supplied').toString()),
                      Icons.contact_phone),
                ],
                const SizedBox(height: 8),
                const Text('REGISTERED STREAMERS', style: TextStyle(color: _gold, fontWeight: FontWeight.w800)),
                if (members.isEmpty)
                  const Padding(padding: EdgeInsets.all(12), child: Text('No streamer registrations are linked to this agency yet.', style: TextStyle(color: _muted)))
                else
                  for (final member in members)
                    Card(color: _panel, child: ListTile(
                      leading: const Icon(Icons.person, color: _gold),
                      title: Text((member['display_name'] ?? 'ZOONL Streamer').toString(), style: const TextStyle(color: Colors.white)),
                      subtitle: Text(
                        'ZOONL ID: ' + (member['zoonl_id'] ?? 'Not assigned').toString() +
                        ' • ' + (member['member_role'] ?? 'streamer').toString() +
                        '\nStatus: ' + (member['member_status'] ?? 'pending').toString(),
                        style: const TextStyle(color: _muted, fontSize: 10),
                      ),
                    )),
              ] else
                _portalCard('NO APPROVED AGENCY LINKED', 'Your application status is shown below. The full Agency Portal activates after Owner approval and official agency code issuance.', Icons.info_outline),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _openAgencyApplication,
                icon: const Icon(Icons.add_business),
                label: const Text('START AGENCY APPLICATION'),
              ),
              const SizedBox(height: 12),
              const Text('YOUR AGENCY APPLICATION HISTORY', style: TextStyle(color: _gold, fontWeight: FontWeight.w800)),
              if (applications.isEmpty)
                const Padding(padding: EdgeInsets.all(12), child: Text('No agency applications submitted.', style: TextStyle(color: _muted)))
              else
                for (final app in applications)
                  Card(color: _panel, child: ListTile(
                    leading: const Icon(Icons.assignment_outlined, color: _gold),
                    title: Text((app['proposed_name'] ?? 'Agency application').toString(), style: const TextStyle(color: Colors.white)),
                    subtitle: Text(
                      'Type: ' + (app['agency_type'] ?? '').toString() +
                      ' • Deposit: USD ' + (app['deposit_amount'] ?? 300).toString() +
                      '\nApplication: ' + (app['application_status'] ?? 'pending').toString() +
                      ' • Deposit: ' + (app['deposit_status'] ?? 'pending').toString(),
                      style: const TextStyle(color: _muted, fontSize: 10),
                    ),
                  )),
            ]),
    );
  }

  Widget _agencyMetric(String label, String value, IconData icon) => Container(
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(13), border: Border.all(color: const Color(0xFF1C5967))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: _gold, size: 20),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
      Text(label, style: const TextStyle(color: _muted, fontSize: 9)),
    ]),
  );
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
    gradient: const LinearGradient(colors: [Color(0xFF293B49), _panel, _bg]),
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: _gold.withOpacity(.55)),
  ),
  child: Row(children: [
    Container(width: 48, height: 48, decoration: BoxDecoration(color: _gold.withOpacity(.14), borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: _gold, size: 26)),
    const SizedBox(width: 13),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: _gold, fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: .8)),
      const SizedBox(height: 4),
      Text(subtitle, style: const TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w700)),
    ])),
    const Icon(Icons.verified, color: _teal),
  ]),
);

Widget _portalCard(String title, String body, IconData icon) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(15),
  decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFF1C5967))),
  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: _gold, size: 24),
    const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: _gold, fontSize: 12, fontWeight: FontWeight.w800)),
      const SizedBox(height: 5),
      Text(body, style: const TextStyle(color: _muted, fontSize: 11, height: 1.45)),
    ])),
  ]),
);
