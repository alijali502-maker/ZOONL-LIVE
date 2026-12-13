import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';
import 'core/backend.dart';
import 'profile_edit_screen.dart';

const Color _cream = Color(0xFFF5F2FA);
const Color _panel = Color(0xFFFFFFFF);
const Color _accent = Color(0xFF8B5CF6);
const Color _muted = Color(0xFF687386);

class SettingsCenterScreen extends StatefulWidget {
  const SettingsCenterScreen({super.key});
  @override
  State<SettingsCenterScreen> createState() => _SettingsCenterScreenState();
}

class _SettingsCenterScreenState extends State<SettingsCenterScreen> {
  final db = Supabase.instance.client;
  bool loading = true;
  String messageMode = 'friends_only';
  List<UserIdentity> identities = [];
  List<Map<String, dynamic>> blocked = [];
  String? error;
  String get uid => db.auth.currentUser?.id ?? '';

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final user = db.auth.currentUser;
      final prefs = await db.from('messaging_preferences').select('allow_messages_from').eq('user_id', uid).maybeSingle();
      if (prefs == null) {
        await db.from('messaging_preferences').upsert({'user_id': uid, 'allow_messages_from': 'friends_only'});
      }
      final blockRows = await db.from('user_blocks').select('blocked_id').eq('blocker_id', uid);
      final ids = List<Map<String, dynamic>>.from(blockRows).map((r) => r['blocked_id'].toString()).toList();
      List<Map<String, dynamic>> people = [];
      if (ids.isNotEmpty) {
        final rows = await db.from('user_public_profiles').select('user_id,zoonl_id,username,display_name,avatar_url').inFilter('user_id', ids);
        people = List<Map<String, dynamic>>.from(rows);
      }
      if (!mounted) return;
      setState(() {
        identities = user?.identities ?? <UserIdentity>[];
        messageMode = (prefs?['allow_messages_from'] ?? 'friends_only').toString();
        blocked = people;
        loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); loading = false; });
    }
  }

  void _notice(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _link(OAuthProvider provider) async {
    try {
      await AuthService.linkIdentity(provider, redirectTo: AuthService.mobileRedirectUri);
      _notice('Continue with the provider to finish linking your account.');
    } catch (e) { _notice('Account linking failed: $e'); }
  }

  Future<void> _linkWhatsAppNumber() async {
    final phoneController = TextEditingController();
    final phone = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Link WhatsApp number'),
        content: TextField(
          controller: phoneController,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Phone number with country code',
            hintText: '+971501234567',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, phoneController.text.trim()),
            child: const Text('Send code'),
          ),
        ],
      ),
    );
    phoneController.dispose();
    if (phone == null) return;

    final normalizedPhone = phone.replaceAll(RegExp(r'[\s()-]'), '');
    if (!RegExp(r'^\+[1-9][0-9]+
    if (identities.length < 2) { _notice('Keep at least one sign-in method linked.'); return; }
    final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Unlink account?'),
      content: Text('Remove the ' + (identity.provider ?? 'selected') + ' sign-in method from this account?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Unlink')),
      ],
    ));
    if (yes != true) return;
    try { await AuthService.unlinkIdentity(identity); await _load(); _notice('Sign-in method unlinked.'); }
    catch (e) { _notice('Could not unlink account: $e'); }
  }

  Future<void> _changePassword() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Change password'),
      content: TextField(controller: controller, obscureText: true, decoration: const InputDecoration(labelText: 'New password (8+ characters)')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Save')),
      ],
    ));
    if (value == null) { controller.dispose(); return; }
    try {
      if (value.length < 8) throw ArgumentError('Use at least 8 characters.');
      await db.auth.updateUser(UserAttributes(password: value));
      _notice('Password updated.');
    } catch (e) { _notice('Password update failed: $e'); }
    finally { controller.dispose(); }
  }

  Future<void> _setMessageMode(String value) async {
    setState(() => messageMode = value);
    try {
      await db.from('messaging_preferences').upsert({'user_id': uid, 'allow_messages_from': value});
      _notice('Message privacy saved.');
    } catch (e) {
      _notice('Could not save message privacy: $e');
      await _load();
    }
  }

  Future<void> _unblock(Map<String, dynamic> person) async {
    try {
      await db.from('user_blocks').delete().eq('blocker_id', uid).eq('blocked_id', person['user_id']);
      await _load();
      _notice('User unblocked.');
    } catch (e) { _notice('Could not unblock user: $e'); }
  }

  Future<void> _showBlockedUsers() async {
    await _load();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context, backgroundColor: _panel, isScrollControlled: true,
      builder: (ctx) => SafeArea(child: SizedBox(
        height: MediaQuery.of(ctx).size.height * .55,
        child: Column(children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('Blocked users', style: TextStyle(color: Color(0xFF30264A), fontSize: 18, fontWeight: FontWeight.bold))),
          Expanded(child: blocked.isEmpty
            ? const Center(child: Text('No blocked users.', style: TextStyle(color: _muted)))
            : ListView.builder(itemCount: blocked.length, itemBuilder: (_, i) {
                final person = blocked[i];
                final avatar = (person['avatar_url'] ?? '').toString();
                return ListTile(
                  leading: CircleAvatar(backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null, child: avatar.startsWith('http') ? null : const Icon(Icons.person)),
                  title: Text((person['display_name'] ?? person['username'] ?? 'ZOONL User').toString(), style: const TextStyle(color: Color(0xFF30264A))),
                  subtitle: Text('ID: ' + (person['zoonl_id'] ?? '').toString(), style: const TextStyle(color: _muted)),
                  trailing: TextButton(onPressed: () { Navigator.pop(ctx); _unblock(person); }, child: const Text('Unblock')),
                );
              })),
        ]),
      )),
    );
  }

  Future<void> _reportProblem() async {
    final subject = TextEditingController();
    final detail = TextEditingController();
    final result = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Report a problem'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: subject, decoration: const InputDecoration(labelText: 'Subject')),
        TextField(controller: detail, minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: 'Details')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit')),
      ],
    ));
    if (result != true) { subject.dispose(); detail.dispose(); return; }
    try {
      if (subject.text.trim().isEmpty || detail.text.trim().isEmpty) throw ArgumentError('Enter a subject and details.');
      await db.from('user_reports').insert({'reporter_id': uid, 'report_type': 'support', 'description': subject.text.trim() + '\n' + detail.text.trim()});
      _notice('Report submitted.');
    } catch (e) { _notice('Could not submit report: $e'); }
    finally { subject.dispose(); detail.dispose(); }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Log out?'),
      content: const Text('You will need to sign in again to use ZOONL LIVE.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Log out')),
      ],
    ));
    if (confirmed != true) return;
    try { await Backend.logout(); }
    catch (e) { _notice('Logout failed: $e'); }
  }

  Widget _section(String title, List<Widget> children) => Container(
    margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.fromLTRB(14, 13, 14, 6),
    decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE5DDF0))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(left: 4, bottom: 5), child: Text(title.toUpperCase(), style: const TextStyle(color: Color(0xFFBFA8F2), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1))),
      ...children,
    ]),
  );

  Widget _tile(IconData icon, String title, String subtitle, VoidCallback action) => ListTile(
    contentPadding: EdgeInsets.zero, leading: Icon(icon, color: _accent),
    title: Text(title, style: const TextStyle(color: Color(0xFF30264A), fontWeight: FontWeight.w600)),
    subtitle: Text(subtitle, style: const TextStyle(color: _muted, fontSize: 12)),
    trailing: const Icon(Icons.chevron_right, color: _muted), onTap: action,
  );

  @override
  Widget build(BuildContext context) {
    final user = db.auth.currentUser;
    return Scaffold(
      backgroundColor: _cream,
      appBar: AppBar(title: const Text('Settings & Security'), backgroundColor: const Color(0xFFF0EAF8), foregroundColor: const Color(0xFF30264A), elevation: 0),
      body: loading ? const Center(child: CircularProgressIndicator()) : error != null
        ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(error!, style: const TextStyle(color: Color(0xFF30264A)))))
        : ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 28), children: [
          Container(
            padding: const EdgeInsets.all(16), margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFE7DDF8), Color(0xFFDDF3F4)]), borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('ZOONL LIVE ACCOUNT', style: TextStyle(color: Color(0xFF30264A), fontWeight: FontWeight.w900, letterSpacing: 1)),
              const SizedBox(height: 5),
              Text(user?.email ?? user?.phone ?? 'Signed-in account', style: const TextStyle(color: Color(0xFF687386))),
            ]),
          ),
          _section('Account', [
            _tile(Icons.person_outline, 'Profile information', 'Photo, display name, country and bio', () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const ProfileEditScreen()))),
            _tile(Icons.link, 'Link Google account', 'Connect another supported sign-in method', () => _link(OAuthProvider.google)),
            _tile(Icons.facebook, 'Link Facebook account', 'Connect Facebook sign-in', () => _link(OAuthProvider.facebook)),
            _tile(Icons.chat_bubble_outline, 'Link WhatsApp number', user?.phone?.isNotEmpty == true ? 'Linked: ' + user!.phone! : 'Verify your number to enable WhatsApp OTP login', _linkWhatsAppNumber),
            for (final identity in identities)
              ListTile(
                contentPadding: EdgeInsets.zero, leading: const Icon(Icons.verified_user_outlined, color: _accent),
                title: Text((identity.provider ?? 'Sign-in provider').toUpperCase(), style: const TextStyle(color: Color(0xFF30264A))),
                subtitle: Text('Connected sign-in identity', style: const TextStyle(color: _muted, fontSize: 12)),
                trailing: identity.provider == 'phone'
                    ? null
                    : TextButton(onPressed: identities.length < 2 ? null : () => _unlink(identity), child: const Text('Unlink')),
              ),
          ]),
          _section('Security', [
            _tile(Icons.password, 'Change password', 'Update the password for this account', _changePassword),
            _tile(Icons.refresh, 'Refresh secure session', 'Refresh the current Supabase sign-in session', () async {
              try { await AuthService.refreshSession(); _notice('Session refreshed.'); }
              catch (e) { _notice('Session refresh failed: $e'); }
            }),
          ]),
          _section('Privacy & safety', [
            Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Who can message me?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              const SizedBox(height: 7),
              DropdownButtonFormField<String>(
                value: messageMode,
                dropdownColor: Colors.white,
                decoration: const InputDecoration(filled: true, fillColor: Color(0xFFF5F1FA), border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'friends_only', child: Text('Friends only')),
                  DropdownMenuItem(value: 'everyone', child: Text('Everyone')),
                ],
                onChanged: (v) { if (v != null) _setMessageMode(v); },
              ),
            ])),
            _tile(Icons.block, 'Blocked users', 'Review and unblock accounts', _showBlockedUsers),
            _tile(Icons.flag_outlined, 'Report a problem', 'Send a report to the ZOONL safety team', _reportProblem),
          ]),
          const SizedBox(height: 6),
          Center(
            child: SizedBox(
              width: 218,
              height: 58,
              child: OutlinedButton(
                onPressed: _logout,
                style: OutlinedButton.styleFrom(
                  backgroundColor: const Color(0xFF70558E),
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFFFFD98A), width: 1.4),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  elevation: 5,
                  shadowColor: const Color(0x887B55A8),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Image.network(
                      'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796890846545.png',
                      width: 198,
                      height: 50,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, __, ___) => const Icon(Icons.logout, color: Colors.white, size: 30),
                    ),
                    const Text('LOG OUT', style: TextStyle(
                      fontWeight: FontWeight.w900,
                      letterSpacing: .7,
                      shadows: [Shadow(color: Color(0xAA321044), blurRadius: 6)],
                    )),
                  ],
                ),
              ),
            ),
          ),
        ]),
    );
  }
}
).hasMatch(normalizedPhone) ||
        normalizedPhone.length < 8 ||
        normalizedPhone.length > 16) {
      _notice('Enter the full number in international format, for example +971501234567.');
      return;
    }

    final otpController = TextEditngController();
    try {
      // Supabase phone-change verification sends the linking code by SMS.
      await db.auth.updateUser(UserAttributes(phone: normalizedPhone));
      if (!mounted) return;
      _notice('Verification code sent by SMS. Enter it to link this number.');

      final otp = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Verify phone number'),
          content: TextField(
            controller: otpController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'SMS verification code'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, otpController.text.trim()),
              child: const Text('Verify'),
            ),
          ],
        ),
      );
      if (otp == null || otp.isEmpty) return;

      await db.auth.verifyOTP(
        phone: normalizedPhone,
        token: otp,
        type: OtpType.phoneChange,
      );
      await db.auth.getUser();
      await _load();
      _notice('Number linked. WhatsApp OTP can be used at login when WhatsApp delivery is enabled.');
    } catch (e) {
      _notice('Could not link this number: $e');
    } finally {
      otpController.dispose();
    }
  }

  Future<void> _unlink(UserIdentity identity) async {
    if (identities.length < 2) { _notice('Keep at least one sign-in method linked.'); return; }
    final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Unlink account?'),
      content: Text('Remove the ' + (identity.provider ?? 'selected') + ' sign-in method from this account?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Unlink')),
      ],
    ));
    if (yes != true) return;
    try { await AuthService.unlinkIdentity(identity); await _load(); _notice('Sign-in method unlinked.'); }
    catch (e) { _notice('Could not unlink account: $e'); }
  }

  Future<void> _changePassword() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Change password'),
      content: TextField(controller: controller, obscureText: true, decoration: const InputDecoration(labelText: 'New password (8+ characters)')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Save')),
      ],
    ));
    if (value == null) { controller.dispose(); return; }
    try {
      if (value.length < 8) throw ArgumentError('Use at least 8 characters.');
      await db.auth.updateUser(UserAttributes(password: value));
      _notice('Password updated.');
    } catch (e) { _notice('Password update failed: $e'); }
    finally { controller.dispose(); }
  }

  Future<void> _setMessageMode(String value) async {
    setState(() => messageMode = value);
    try {
      await db.from('messaging_preferences').upsert({'user_id': uid, 'allow_messages_from': value});
      _notice('Message privacy saved.');
    } catch (e) {
      _notice('Could not save message privacy: $e');
      await _load();
    }
  }

  Future<void> _unblock(Map<String, dynamic> person) async {
    try {
      await db.from('user_blocks').delete().eq('blocker_id', uid).eq('blocked_id', person['user_id']);
      await _load();
      _notice('User unblocked.');
    } catch (e) { _notice('Could not unblock user: $e'); }
  }

  Future<void> _showBlockedUsers() async {
    await _load();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context, backgroundColor: _panel, isScrollControlled: true,
      builder: (ctx) => SafeArea(child: SizedBox(
        height: MediaQuery.of(ctx).size.height * .55,
        child: Column(children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('Blocked users', style: TextStyle(color: Color(0xFF30264A), fontSize: 18, fontWeight: FontWeight.bold))),
          Expanded(child: blocked.isEmpty
            ? const Center(child: Text('No blocked users.', style: TextStyle(color: _muted)))
            : ListView.builder(itemCount: blocked.length, itemBuilder: (_, i) {
                final person = blocked[i];
                final avatar = (person['avatar_url'] ?? '').toString();
                return ListTile(
                  leading: CircleAvatar(backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null, child: avatar.startsWith('http') ? null : const Icon(Icons.person)),
                  title: Text((person['display_name'] ?? person['username'] ?? 'ZOONL User').toString(), style: const TextStyle(color: Color(0xFF30264A))),
                  subtitle: Text('ID: ' + (person['zoonl_id'] ?? '').toString(), style: const TextStyle(color: _muted)),
                  trailing: TextButton(onPressed: () { Navigator.pop(ctx); _unblock(person); }, child: const Text('Unblock')),
                );
              })),
        ]),
      )),
    );
  }

  Future<void> _reportProblem() async {
    final subject = TextEditingController();
    final detail = TextEditingController();
    final result = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Report a problem'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: subject, decoration: const InputDecoration(labelText: 'Subject')),
        TextField(controller: detail, minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: 'Details')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit')),
      ],
    ));
    if (result != true) { subject.dispose(); detail.dispose(); return; }
    try {
      if (subject.text.trim().isEmpty || detail.text.trim().isEmpty) throw ArgumentError('Enter a subject and details.');
      await db.from('user_reports').insert({'reporter_id': uid, 'report_type': 'support', 'description': subject.text.trim() + '\n' + detail.text.trim()});
      _notice('Report submitted.');
    } catch (e) { _notice('Could not submit report: $e'); }
    finally { subject.dispose(); detail.dispose(); }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Log out?'),
      content: const Text('You will need to sign in again to use ZOONL LIVE.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Log out')),
      ],
    ));
    if (confirmed != true) return;
    try { await Backend.logout(); }
    catch (e) { _notice('Logout failed: $e'); }
  }

  Widget _section(String title, List<Widget> children) => Container(
    margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.fromLTRB(14, 13, 14, 6),
    decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE5DDF0))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(left: 4, bottom: 5), child: Text(title.toUpperCase(), style: const TextStyle(color: Color(0xFFBFA8F2), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1))),
      ...children,
    ]),
  );

  Widget _tile(IconData icon, String title, String subtitle, VoidCallback action) => ListTile(
    contentPadding: EdgeInsets.zero, leading: Icon(icon, color: _accent),
    title: Text(title, style: const TextStyle(color: Color(0xFF30264A), fontWeight: FontWeight.w600)),
    subtitle: Text(subtitle, style: const TextStyle(color: _muted, fontSize: 12)),
    trailing: const Icon(Icons.chevron_right, color: _muted), onTap: action,
  );

  @override
  Widget build(BuildContext context) {
    final user = db.auth.currentUser;
    return Scaffold(
      backgroundColor: _cream,
      appBar: AppBar(title: const Text('Settings & Security'), backgroundColor: const Color(0xFFF0EAF8), foregroundColor: const Color(0xFF30264A), elevation: 0),
      body: loading ? const Center(child: CircularProgressIndicator()) : error != null
        ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(error!, style: const TextStyle(color: Color(0xFF30264A)))))
        : ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 28), children: [
          Container(
            padding: const EdgeInsets.all(16), margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFE7DDF8), Color(0xFFDDF3F4)]), borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('ZOONL LIVE ACCOUNT', style: TextStyle(color: Color(0xFF30264A), fontWeight: FontWeight.w900, letterSpacing: 1)),
              const SizedBox(height: 5),
              Text(user?.email ?? user?.phone ?? 'Signed-in account', style: const TextStyle(color: Color(0xFF687386))),
            ]),
          ),
          _section('Account', [
            _tile(Icons.person_outline, 'Profile information', 'Photo, display name, country and bio', () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const ProfileEditScreen()))),
            _tile(Icons.link, 'Link Google account', 'Connect another supported sign-in method', () => _link(OAuthProvider.google)),
            _tile(Icons.facebook, 'Link Facebook account', 'Connect Facebook sign-in', () => _link(OAuthProvider.facebook)),
            for (final identity in identities)
              ListTile(
                contentPadding: EdgeInsets.zero, leading: const Icon(Icons.verified_user_outlined, color: _accent),
                title: Text((identity.provider ?? 'Sign-in provider').toUpperCase(), style: const TextStyle(color: Color(0xFF30264A))),
                subtitle: Text('Connected sign-in identity', style: const TextStyle(color: _muted, fontSize: 12)),
                trailing: TextButton(onPressed: identities.length < 2 ? null : () => _unlink(identity), child: const Text('Unlink')),
              ),
          ]),
          _section('Security', [
            _tile(Icons.password, 'Change password', 'Update the password for this account', _changePassword),
            _tile(Icons.refresh, 'Refresh secure session', 'Refresh the current Supabase sign-in session', () async {
              try { await AuthService.refreshSession(); _notice('Session refreshed.'); }
              catch (e) { _notice('Session refresh failed: $e'); }
            }),
          ]),
          _section('Privacy & safety', [
            Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Who can message me?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              const SizedBox(height: 7),
              DropdownButtonFormField<String>(
                value: messageMode,
                dropdownColor: Colors.white,
                decoration: const InputDecoration(filled: true, fillColor: Color(0xFFF5F1FA), border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'friends_only', child: Text('Friends only')),
                  DropdownMenuItem(value: 'everyone', child: Text('Everyone')),
                ],
                onChanged: (v) { if (v != null) _setMessageMode(v); },
              ),
            ])),
            _tile(Icons.block, 'Blocked users', 'Review and unblock accounts', _showBlockedUsers),
            _tile(Icons.flag_outlined, 'Report a problem', 'Send a report to the ZOONL safety team', _reportProblem),
          ]),
          const SizedBox(height: 6),
          Center(
            child: SizedBox(
              width: 218,
              height: 58,
              child: OutlinedButton(
                onPressed: _logout,
                style: OutlinedButton.styleFrom(
                  backgroundColor: const Color(0xFF70558E),
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFFFFD98A), width: 1.4),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  elevation: 5,
                  shadowColor: const Color(0x887B55A8),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Image.network(
                      'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796890846545.png',
                      width: 198,
                      height: 50,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, __, ___) => const Icon(Icons.logout, color: Colors.white, size: 30),
                    ),
                    const Text('LOG OUT', style: TextStyle(
                      fontWeight: FontWeight.w900,
                      letterSpacing: .7,
                      shadows: [Shadow(color: Color(0xAA321044), blurRadius: 6)],
                    )),
                  ],
                ),
              ),
            ),
          ),
        ]),
    );
  }
}
