import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'profile_edit_screen.dart';
import 'core/zoonl_theme.dart';
import 'earnings_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ProfileSocialWalletScreen extends StatefulWidget {
  const ProfileSocialWalletScreen({super.key});

  @override
  State<ProfileSocialWalletScreen> createState() => _ProfileSocialWalletScreenState();
}

class _ProfileSocialWalletScreenState extends State<ProfileSocialWalletScreen> {
  final SupabaseClient db = Supabase.instance.client;
  bool loading = true;
  String? error;
  Map<String, dynamic> profile = {};
  Map<String, dynamic> publicProfile = {};
  Map<String, dynamic> wallet = {};
  Map<String, dynamic> wealthLevelData = {};
  Map<String, dynamic> talentLevelData = {};
  List<Map<String, dynamic>> userLevelRows = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> talentLevelRows = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> talentTierRows = <Map<String, dynamic>>[];
  Map<String, dynamic> talentTierData = {};
  String profileFrameUrl = '';
  List<Map<String, dynamic>> followers = [];
  List<Map<String, dynamic>> following = [];
  List<Map<String, dynamic>> friends = [];
  List<Map<String, dynamic>> channels = [];
  List<Map<String, dynamic>> requests = [];
  List<Map<String, dynamic>> requestSenders = [];
  Set<String> followingIds = <String>{};
  String selectedList = 'Followers';

  String get uid => db.auth.currentUser?.id ?? '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (uid.isEmpty) {
      setState(() { loading = false; error = 'Please sign in again.'; });
      return;
    }
    setState(() { loading = true; error = null; });
    try {
      final profileRow = await db.from('profiles').select().eq('id', uid).maybeSingle();
      int? authoritativeWealthLevel;
      try {
        final levelValue = await db.rpc('zoonl_my_level');
        if (levelValue is num) authoritativeWealthLevel = levelValue.toInt();
      } catch (_) {
        // Fall back to the synchronized profiles.wealth_level value if RPC is unavailable.
      }
      final publicRow = await db.from('user_public_profiles').select().eq('user_id', uid).maybeSingle();
      final walletRow = await db.from('wallets').select().eq('user_id', uid).maybeSingle();
      final wealthRow = await db.from('wealth_levels').select().eq('level', authoritativeWealthLevel ?? profileRow?['wealth_level'] ?? 1).maybeSingle();
      final talentRow = await db.from('talent_levels').select('level,tier,required_exp,required_coins').eq('level', profileRow?['talent_level'] ?? 1).maybeSingle();
      List<Map<String, dynamic>> loadedUserLevelRows = <Map<String, dynamic>>[];
      List<Map<String, dynamic>> loadedTalentLevelRows = <Map<String, dynamic>>[];
      List<Map<String, dynamic>> loadedTalentTierRows = <Map<String, dynamic>>[];
      Map<String, dynamic> loadedTalentTier = <String, dynamic>{};
      try {
        final levelRows = await db.from('wealth_levels').select().order('level', ascending: true);
        loadedUserLevelRows = List<Map<String, dynamic>>.from(levelRows);
      } catch (_) {
        // Keep the profile visible even if the optional level ladder is unavailable.
      }
      try {
        final talentRows = await db.from('talent_levels').select().order('level', ascending: true);
        loadedTalentLevelRows = List<Map<String, dynamic>>.from(talentRows);
        final tierRows = await db.from('talent_tiers').select().order('tier', ascending: true);
        loadedTalentTierRows = List<Map<String, dynamic>>.from(tierRows);
        final activeTier = (talentRow?['tier'] as num?)?.toInt() ?? 1;
        loadedTalentTier = loadedTalentTierRows.firstWhere(
          (row) => (row['tier'] as num?)?.toInt() == activeTier,
          orElse: () => <String, dynamic>{},
        );
      } catch (_) {
        // The main profile remains available if optional Talent presentation data is unavailable.
      }
      String loadedFrameUrl = '';
      String equippedBackgroundUrl = '';
      try {
        final activeStyle = await db.from('zoonl_live_active_styles')
            .select('active_frame_code,active_profile_bg_code')
            .eq('user_id', uid)
            .eq('project_name', 'ZOONL LIVE')
            .maybeSingle();
        final frameCode = (activeStyle?['active_frame_code'] ?? '').toString();
        final backgroundCode = (activeStyle?['active_profile_bg_code'] ?? '').toString();
        if (frameCode.isNotEmpty) {
          final frameItem = await db.from('zoonl_live_cosmetics')
              .select('media_url,item_type').eq('zoonl_item_code', frameCode)
              .eq('item_type', 'AVATAR_FRAME').maybeSingle();
          loadedFrameUrl = (frameItem?['media_url'] ?? '').toString();
        }
        if (backgroundCode.isNotEmpty) {
          final backgroundItem = await db.from('zoonl_live_cosmetics')
              .select('media_url,item_type').eq('zoonl_item_code', backgroundCode)
              .eq('item_type', 'PROFILE_BG').maybeSingle();
          equippedBackgroundUrl = (backgroundItem?['media_url'] ?? '').toString();
        }
      } catch (_) {
        // Cosmetic loading must never block the main profile.
      }
      final followerRows = await db.from('user_follows').select('follower_id,following_id').eq('following_id', uid);
      final followingRows = await db.from('user_follows').select('follower_id,following_id').eq('follower_id', uid);
      final friendshipRows = await db.from('friendships').select('user_one,user_two').or('user_one.eq.$uid,user_two.eq.$uid');
      final channelRows = await db.from('manual_topup_payment_channels').select().eq('is_active', true);
      final requestRows = await db.from('friend_requests').select().eq('receiver_id', uid).eq('status', 'pending');
      profileFrameUrl = loadedFrameUrl;
      profile = Map<String, dynamic>.from(profileRow ?? {});
      if (authoritativeWealthLevel != null) profile['wealth_level'] = authoritativeWealthLevel;
      final uploadedBackground = (profile['profile_background_url'] ?? '').toString();
      if (uploadedBackground.isEmpty && equippedBackgroundUrl.startsWith('http')) {
        profile['profile_background_url'] = equippedBackgroundUrl;
      }
      publicProfile = Map<String, dynamic>.from(publicRow ?? {});
      wallet = Map<String, dynamic>.from(walletRow ?? {});
      wealthLevelData = Map<String, dynamic>.from(wealthRow ?? {});
      talentLevelData = Map<String, dynamic>.from(talentRow ?? {});
      talentTierData = loadedTalentTier;
      userLevelRows = loadedUserLevelRows;
      talentLevelRows = loadedTalentLevelRows;
      talentTierRows = loadedTalentTierRows;
      channels = List<Map<String, dynamic>>.from(channelRows);
      requests = List<Map<String, dynamic>>.from(requestRows);
      requestSenders = await _profilesFor(requests.map((r) => r['sender_id'].toString()).toList());
      followers = await _profilesFor(followerRows.map((e) => e['follower_id'].toString()).toList());
      followingIds = followingRows.map((e) => e['following_id'].toString()).toSet();
      following = await _profilesFor(followingIds.toList());
      final friendIds = friendshipRows.map((e) =>
        e['user_one'] == uid ? e['user_two'].toString() : e['user_one'].toString()).toList();
      friends = await _profilesFor(friendIds);
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<List<Map<String, dynamic>>> _profilesFor(List<String> ids) async {
    if (ids.isEmpty) return [];
    final rows = await db.from('user_public_profiles').select('user_id,zoonl_id,username,avatar_url,bio').inFilter('user_id', ids);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _follow(Map<String, dynamic> person, bool follow) async {
    final target = person['user_id'].toString();
    try {
      if (follow) {
        await db.from('user_follows').insert({'follower_id': uid, 'following_id': target});
      } else {
        await db.from('user_follows').delete().eq('follower_id', uid).eq('following_id', target);
      }
      await _load();
    } catch (e) { _message('Follow action failed: $e'); }
  }

  Future<void> _friendRequest(String target) async {
    try {
      final existingFriend = await db.from('friendships').select('id')
          .or('and(user_one.eq.$uid,user_two.eq.$target),and(user_one.eq.$target,user_two.eq.$uid)').limit(1);
      if ((existingFriend as List).isNotEmpty) {
        _message('You are already friends.');
        return;
      }
      final existingRequests = await db.from('friend_requests').select('id,status')
          .or('and(sender_id.eq.$uid,receiver_id.eq.$target),and(sender_id.eq.$target,receiver_id.eq.$uid)');
      if ((existingRequests as List).any((row) => row['status'] == 'pending')) {
        _message('A friend request is already pending.');
        return;
      }
      await db.from('friend_requests').insert({'sender_id': uid, 'receiver_id': target, 'status': 'pending'});
      _message('Friend request sent.');
      await _load();
    } catch (e) { _message('Could not send request: $e'); }
  }

  Future<void> _respondRequest(Map<String, dynamic> request, bool accept) async {
    try {
      await db.from('friend_requests').update({'status': accept ? 'accepted' : 'rejected'})
        .eq('id', request['id']).eq('receiver_id', uid);
      await _load();
    } catch (e) { _message('Could not update request: $e'); }
  }

  Future<void> _openChat(Map<String, dynamic> person) async {
    final target = person['user_id'].toString();
    final controller = TextEditingController();
    try {
      final allowed = await db.rpc('can_message_user', params: {'target_user': target});
      if (allowed != true) {
        _message('This user has not enabled messages for you.');
        return;
      }
      final query = 'and(sender_id.eq.' + uid + ',receiver_id.eq.' + target +
          '),and(sender_id.eq.' + target + ',receiver_id.eq.' + uid + ')';
      final initialRows = await db.from('private_messages')
          .select('id,sender_id,receiver_id,message,created_at')
          .or(query).order('created_at');
      var messages = List<Map<String, dynamic>>.from(initialRows);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: ZoonlTheme.background,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) => SizedBox(
            height: MediaQuery.of(ctx).size.height * .68,
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 14, 14, MediaQuery.of(ctx).viewInsets.bottom + 14),
              child: Column(children: [
                Text('Chat with ' + (person['username']?.toString() ?? 'ZOONL User'),
                    style: const TextStyle(fontWeight: FontWeight.w800, color: ZoonlTheme.textPrimary)),
                const SizedBox(height: 10),
                Expanded(child: messages.isEmpty
                    ? const Center(child: Text('No messages yet. Start the conversation.'))
                    : ListView.builder(
                        itemCount: messages.length,
                        itemBuilder: (context, index) {
                          final item = messages[index];
                          final mine = item['sender_id'] == uid;
                          return Align(
                            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .76),
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                              decoration: BoxDecoration(
                                color: mine ? const Color(0xFFDCCBFA) : Colors.white,
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(color: ZoonlTheme.border),
                              ),
                              child: Text(item['message']?.toString() ?? '',
                                  style: const TextStyle(color: ZoonlTheme.textPrimary)),
                            ),
                          );
                        },
                      )),
                Row(children: [
                  Expanded(child: TextField(
                    controller: controller,
                    minLines: 1,
                    maxLines: 4,
                    style: const TextStyle(color: ZoonlTheme.textPrimary),
                    decoration: const InputDecoration(hintText: 'Write a message', filled: true, fillColor: Colors.white),
                  )),
                  IconButton(
                    icon: const Icon(Icons.send, color: ZoonlTheme.champagne),
                    onPressed: () async {
                      final message = controller.text.trim();
                      if (message.isEmpty) return;
                      try {
                        await db.from('private_messages').insert({
                          'sender_id': uid,
                          'receiver_id': target,
                          'message': message,
                        });
                        final refreshed = await db.from('private_messages')
                            .select('id,sender_id,receiver_id,message,created_at')
                            .or(query).order('created_at');
                        setModalState(() {
                          messages = List<Map<String, dynamic>>.from(refreshed);
                          controller.clear();
                        });
                      } catch (e) {
                        _message('Message could not be sent: $e');
                      }
                    },
                  ),
                ]),
              ]),
            ),
          ),
        ),
      );
    } catch (e) {
      _message('Messaging permission check failed: $e');
    } finally {
      controller.dispose();
    }
  }

  Future<void> _topUp(Map<String, dynamic> channel) async {
    final amount = TextEditingController();
    final reference = TextEditingController();
    final pickedReceipt = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (pickedReceipt == null) { _message('Select your payment receipt to continue.'); return; }
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.monetization_on_rounded,
              color: Color(0xFFE3A92F), size: 27),
          const SizedBox(width: 8),
          Expanded(
            child: Text('COIN TOP UP • ${channel['label'] ?? 'Payment'}'),
          ),
        ],
      ),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF3C4),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE3B54D)),
          ),
          child: const Row(
            children: [
              Icon(Icons.monetization_on_rounded,
                  color: Color(0xFF9A6410), size: 30),
              SizedBox(width: 9),
              Expanded(
                child: Text('ZOONL COINS',
                    style: TextStyle(
                      color: Color(0xFF80520D),
                      fontWeight: FontWeight.w900,
                      letterSpacing: .8,
                    )),
              ),
            ],
          ),
        ),
        Text('${channel['payment_method'] ?? ''}\n${channel['account_name'] ?? ''}\n${channel['account_number'] ?? ''}\n${channel['instructions'] ?? ''}'),
        TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount USD')),
        TextField(controller: reference, decoration: const InputDecoration(labelText: 'Payment reference')),
        const Text('Receipt selected. It will be uploaded securely with your request.'),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit'))],
    ));
    if (ok != true) return;
    final parsedAmount = double.tryParse(amount.text.trim());
    if (parsedAmount == null || ![10,20,30,40,50,60].contains(parsedAmount)) {
      _message('Amount must be one of: 10, 20, 30, 40, 50, 60 USD.');
      return;
    }
    if (reference.text.trim().length < 3 || reference.text.trim().length > 120) {
      _message('Payment reference must be 3 to 120 characters.');
      return;
    }
    try {
      final ext = pickedReceipt.name.contains('.') ? pickedReceipt.name.split('.').last.toLowerCase() : 'jpg';
      final receiptPath = '$uid/${DateTime.now().millisecondsSinceEpoch}.$ext';
      await db.storage.from('topup-receipts-private').upload(
        receiptPath, File(pickedReceipt.path),
        fileOptions: FileOptions(contentType: pickedReceipt.mimeType ?? 'image/jpeg', upsert: false),
      );
      await db.rpc('submit_manual_topup_request', params: {
        'p_payment_channel_id': channel['id'],
        'p_amount_usd': parsedAmount,
        'p_payment_reference': reference.text.trim(),
        'p_receipt_path': receiptPath,
      });
      _message('Top-up request submitted for review.');
    } catch (e) { _message('Top-up request failed: $e'); }
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(error!, style: const TextStyle(color: Colors.white)), ElevatedButton(onPressed: _load, child: const Text('Retry'))]));
    final name = (profile['display_name'] ?? publicProfile['username'] ?? 'ZOONL User').toString();
    final avatar = (profile['avatar_url'] ?? publicProfile['avatar_url'] ?? '').toString();
    final profileBackground = (profile['profile_background_url'] ?? '').toString();
    final zoonlId = (publicProfile['zoonl_id'] ?? 'Not assigned').toString();
    final tabs = {'Friends': friends, 'Followers': followers, 'Following': following};
    final people = tabs[selectedList]!;
    return Container(
      color: ZoonlTheme.background,
      child: RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
      Container(padding: const EdgeInsets.all(22), decoration: BoxDecoration(
        color: profileBackground.startsWith('http') ? const Color(0xFF49395F) : null,
        gradient: profileBackground.startsWith('http') ? null : const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4B3D61), Color(0xFF6A547D), Color(0xFF3F3455)],
        ),
        image: profileBackground.startsWith('http')
            ? DecorationImage(
                image: NetworkImage(profileBackground),
                fit: BoxFit.cover,
                alignment: Alignment.center,
                colorFilter: ColorFilter.mode(
                  Colors.black.withOpacity(.46),
                  BlendMode.darken,
                ),
              )
            : null,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xFFD8C6EB))),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const SizedBox(width: 44),
            SizedBox(
              width: 124,
              height: 124,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircleAvatar(radius: 55, backgroundColor: const Color(0xFFBBA6F5),
                    backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                    child: avatar.startsWith('http') ? null : const Icon(Icons.person, size: 52, color: Colors.white)),
                  if (profileFrameUrl.startsWith('http'))
                    IgnorePointer(
                      child: Image.network(
                        profileFrameUrl,
                        width: 124,
                        height: 124,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(width: 44, child: IconButton(
              tooltip: 'Edit profile',
              onPressed: () async {
                final saved = await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(builder: (_) => const ProfileEditScreen()));
                if (saved == true) _load();
              },
              icon: const Icon(Icons.edit, color: Colors.white))),
          ]),
          const SizedBox(height: 12),
          Text(name, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
          Text('ZOONL ID: $zoonlId  •  ${profile['country'] ?? 'Country not set'}', style: const TextStyle(color: Color(0xFFF4EFFA), fontWeight: FontWeight.w700)),
          if ((profile['bio'] ?? publicProfile['bio'] ?? '').toString().isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 10), child: Text((profile['bio'] ?? publicProfile['bio']).toString(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _levelSticker(
                label: 'USER LEVEL',
                level: profile['wealth_level'] ?? 1,
                colors: _levelBadgeColors(wealthLevelData),
                rim: _levelHexColor(wealthLevelData['badge_border'], const Color(0xFFD8C6EB)),
                marker: _wealthMotifIcon((wealthLevelData['motif'] ?? '').toString()),
              ),
              _levelSticker(
                label: (talentTierData['name'] ?? 'TALENT / CROWN').toString(),
                level: profile['talent_level'] ?? 1,
                colors: [
                  _levelHexColor(talentTierData['gradient_from'], const Color(0xFFFB7185)),
                  _levelHexColor(talentTierData['gradient_to'], const Color(0xFFE11D48)),
                ],
                rim: _levelHexColor(talentTierData['rim_color'], const Color(0xFFFDE047)),
                marker: _talentShapeIcon(talentTierData['shape']?.toString() ?? 'heart'),
                threeD: true,
                shape: (talentTierData['shape'] ?? 'heart').toString(),
              ),
              if ((profile['vip_tier'] ?? '').toString().isNotEmpty)
                _levelPill('VIP', profile['vip_tier'], const Color(0xFFF08AC8)),
            ],
          ),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _stat('Friends', friends.length), _stat('Followers', followers.length), _stat('Following', following.length),
          ]),
          if (wealthLevelData.isNotEmpty || talentLevelData.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                [
                  if ((wealthLevelData['title'] ?? wealthLevelData['tier_name'] ?? '').toString().isNotEmpty)
                    'Wealth: ${wealthLevelData['title'] ?? wealthLevelData['tier_name']}',
                  if ((talentLevelData['tier'] ?? '').toString().isNotEmpty)
                    'Talent tier: ${talentLevelData['tier']}',
                ].join('  •  '),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      _balanceCard('Coins', wallet['coins'] ?? profile['coins'] ?? 0, const Color(0xFF38BFC1)),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 9,
        crossAxisSpacing: 9,
        childAspectRatio: 1.18,
        children: [
          _profileFolder(Icons.storefront_rounded, 'Store', const Color(0xFF8B5CF6),
            () => _openCosmeticCatalog(bagOnly: false)),
          _profileFolder(Icons.inventory_2_rounded, 'My Bag', const Color(0xFF35AFA8),
            () => _openCosmeticCatalog(bagOnly: true)),
          _profileFolder(Icons.workspace_premium_rounded, 'My Level', const Color(0xFFE4A94E),
            () => _openLevelDetails()),
          _profileFolder(Icons.auto_awesome_rounded, 'Frames', const Color(0xFFCE79D8),
            () => _openCosmeticCatalog(bagOnly: false, category: 'AVATAR_FRAME')),
          _profileFolder(Icons.wallpaper_rounded, 'Backgrounds', const Color(0xFF5D9ED8),
            () => _openCosmeticCatalog(bagOnly: false, category: 'PROFILE_BG')),
          _profileFolder(Icons.directions_run_rounded, 'Entry Effects', const Color(0xFFE58D59),
            () => _openCosmeticCatalog(bagOnly: false, category: 'ENTRY_EFFECT')),
          _profileFolder(Icons.verified_rounded, 'ID Badges', const Color(0xFF4CAFA1),
            () => _openCosmeticCatalog(bagOnly: false, category: 'ID_BADGE')),
          _profileFolder(Icons.chat_bubble_rounded, 'Chat Bubbles', const Color(0xFF7F8EDB),
            () => _openCosmeticCatalog(bagOnly: false, category: 'CHAT_BUBBLE')),
        ],
      ),
      const SizedBox(height: 10),
      Card(color: Colors.white.withOpacity(.88), child: ListTile(
        leading: const Icon(Icons.trending_up, color: ZoonlTheme.champagne),
        title: const Text('Earnings', style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w700)),
        subtitle: const Text('Streamer Diamonds, separate from Coins and Top Up', style: TextStyle(color: ZoonlTheme.textSecondary)),
        trailing: const Icon(Icons.chevron_right, color: ZoonlTheme.champagne),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EarningsScreen())),
      )),
      const SizedBox(height: 12),
      Row(
        children: const [
          Icon(Icons.monetization_on_rounded,
              color: Color(0xFFFFC94A), size: 22),
          SizedBox(width: 7),
          Text('COIN TOP UP',
              style: TextStyle(
                color: Color(0xFFBFA8F2),
                fontSize: 15,
                fontWeight: FontWeight.bold,
              )),
        ],
      ),
      if (channels.isEmpty) const Text('No active top-up channels are configured.', style: TextStyle(color: Colors.white70))
      else ...channels.map((c) => Card(color: Colors.white.withOpacity(.88), child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFFFE7A1),
          child: Icon(Icons.monetization_on_rounded,
              color: Color(0xFF9A6410)),
        ),
        title: Text(c['label'].toString(), style: const TextStyle(color: ZoonlTheme.textPrimary)),
        subtitle: Text('${c['payment_method']} • ${c['country']}', style: const TextStyle(color: ZoonlTheme.textSecondary)),
        trailing: const Icon(Icons.chevron_right, color: ZoonlTheme.champagne), onTap: () => _topUp(c)))),
      const SizedBox(height: 12),
      _section('FRIENDS & FOLLOWERS'),
      Wrap(spacing: 8, children: tabs.keys.map((t) => ChoiceChip(label: Text(t), selected: selectedList == t,
        onSelected: (_) => setState(() => selectedList = t))).toList()),
      ...people.map((p) => Card(color: Colors.white.withOpacity(.88), child: ListTile(
        leading: CircleAvatar(backgroundImage: (p['avatar_url'] ?? '').toString().startsWith('http') ? NetworkImage(p['avatar_url']) : null,
          child: (p['avatar_url'] ?? '').toString().startsWith('http') ? null : const Icon(Icons.person)),
        title: Text(p['username']?.toString() ?? 'ZOONL User', style: const TextStyle(color: ZoonlTheme.textPrimary)),
        subtitle: Text('ID: ${p['zoonl_id']}', style: const TextStyle(color: ZoonlTheme.textSecondary)),
        trailing: PopupMenuButton<String>(onSelected: (v) {
          if (v == 'message') _openChat(p);
          if (v == 'friend') _friendRequest(p['user_id'].toString());
          if (v == 'follow') _follow(p, true);
          if (v == 'unfollow') _follow(p, false);
        }, itemBuilder: (_) => [
          PopupMenuItem(value: followingIds.contains(p['user_id'].toString()) ? 'unfollow' : 'follow', child: Text(followingIds.contains(p['user_id'].toString()) ? 'Unfollow' : 'Follow')),
          const PopupMenuItem(value: 'friend', child: Text('Add friend')),
          const PopupMenuItem(value: 'message', child: Text('Message')),
        ])))),
      if (requests.isNotEmpty) ...[
        _section('FRIEND REQUESTS'),
        ...requests.map((r) => Card(color: Colors.white.withOpacity(.88), child: ListTile(
          title: Text('Request from ${requestSenders.firstWhere((p) => p['user_id'] == r['sender_id'], orElse: () => {'username': 'ZOONL User'})['username']}', style: const TextStyle(color: ZoonlTheme.textPrimary)),
          subtitle: Text('ZOONL ID: ${requestSenders.firstWhere((p) => p['user_id'] == r['sender_id'], orElse: () => {'zoonl_id': 'Unavailable'})['zoonl_id']}', style: const TextStyle(color: ZoonlTheme.textSecondary)),
          trailing: Wrap(children: [
            IconButton(onPressed: () => _respondRequest(r, true), icon: const Icon(Icons.check, color: Colors.greenAccent)),
            IconButton(onPressed: () => _respondRequest(r, false), icon: const Icon(Icons.close, color: Colors.redAccent)),
          ]))))
      ],
      const SizedBox(height: 12),
      _section('VIP'),
      FutureBuilder<List<Map<String, dynamic>>>(
        future: db.from('user_prime_memberships').select().eq('user_id', uid).eq('is_active', true),
        builder: (context, snap) {
          final memberships = snap.data ?? [];
          return Card(color: Colors.white.withOpacity(.88), child: ListTile(
            leading: const Icon(Icons.workspace_premium, color: Color(0xFFC9A7FF)),
            title: Text(memberships.isEmpty ? 'No active VIP membership' : 'VIP active', style: const TextStyle(color: ZoonlTheme.textPrimary)),
            subtitle: Text(memberships.isEmpty ? 'Membership details will appear here.' : 'Tier ${memberships.first['prime_tier_id']}', style: const TextStyle(color: ZoonlTheme.textSecondary)),
          ));
        },
      ),
    ])));
  }

  Widget _profileFolder(IconData icon, String label, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(17),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.92),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: color.withOpacity(.45)),
          boxShadow: [BoxShadow(color: color.withOpacity(.12), blurRadius: 12, offset: const Offset(0, 4))],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: color, size: 25),
          const SizedBox(height: 6),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800, fontSize: 11)),
        ]),
      ),
    );
  }

  void _openCosmeticCatalog({required bool bagOnly, String category = 'ALL'}) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ZoonlCosmeticCatalogScreen(bagOnly: bagOnly, initialCategory: category),
    )).then((_) {
      if (mounted) _load();
    });
  }

  Color _levelHexColor(dynamic value, Color fallback) {
    final match = RegExp(r'#[0-9A-Fa-f]{6}').firstMatch(value?.toString() ?? '');
    if (match == null) return fallback;
    return Color(int.parse(match.group(0)!.substring(1), radix: 16) | 0xFF000000);
  }

  List<Color> _levelBadgeColors(Map<String, dynamic> row) {
    final matches = RegExp(r'#[0-9A-Fa-f]{6}')
        .allMatches(row['badge_gradient']?.toString() ?? '')
        .map((match) => Color(int.parse(match.group(0)!.substring(1), radix: 16) | 0xFF000000))
        .toList();
    if (matches.isEmpty) {
      return const [Color(0xFFD8C6EB), Color(0xFFB69ACF), Color(0xFFE8D4AE)];
    }
    if (matches.length == 1) return [matches.first, matches.first];
    return [matches.first, matches[matches.length ~/ 2], matches.last];
  }

  IconData _talentShapeIcon(String shape) {
    switch (shape.toLowerCase()) {
      case 'diamond': return Icons.diamond_rounded;
      case 'crown': return Icons.workspace_premium_rounded;
      case 'heart': return Icons.favorite_rounded;
      default: return Icons.workspace_premium_rounded;
    }
  }

  IconData _wealthMotifIcon(String motif) {
    switch (motif.toLowerCase()) {
      case 'lion':
      case 'tiger':
        return Icons.pets_rounded;
      case 'floral':
        return Icons.local_florist_rounded;
      case 'orbit':
        return Icons.blur_circular_rounded;
      case 'crown':
        return Icons.workspace_premium_rounded;
      default:
        return Icons.stars_rounded;
    }
  }

  Widget _levelSticker({
    required String label,
    required dynamic level,
    required List<Color> colors,
    required Color rim,
    required IconData marker,
    bool compact = false,
    bool threeD = false,
    String shape = 'crown',
  }) {
    final base = colors.isNotEmpty ? colors.first : const Color(0xFF8B78B8);
    final middle = colors.length > 1 ? colors[1] : base;
    final accent = colors.length > 2 ? colors.last : middle;
    final width = compact ? 68.0 : 76.0;
    final height = compact ? 23.0 : 26.0;
    if (threeD) {
      // Keep the receiver Crown/Demon emblem compact and proportionate to its
      // short level ribbon. The ribbon stays short; the emblem slightly overlaps it.
      // The receiver emblem is intentionally smaller; keep the approved ribbon
      // dimensions unchanged so the level plate remains readable and compact.
      final badgeSize = compact ? 32.0 : 35.0;
      final ribbonWidth = compact ? 46.0 : 56.0;
      final ribbonHeight = compact ? 18.0 : 21.0;
      final levelText = level is num
          ? level.toInt().toString().padLeft(2, '0')
          : level.toString();
      // Keep the 3D crown/diamond prominent and overlap the short level ribbon,
      // so there is no white gap between the emblem and its level plate.
      final emblemShape = shape.toLowerCase() == 'heart' ? 'diamond' : shape.toLowerCase();
      return Tooltip(
        message: label,
        child: SizedBox(
          width: badgeSize + ribbonWidth - 12,
          height: 26,
          child: Stack(
            alignment: Alignment.centerLeft,
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: badgeSize - 12,
                child: Container(
                  width: ribbonWidth,
                  height: ribbonHeight,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    shape: BeveledRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                      side: BorderSide(color: rim, width: 1.15),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [base, middle, accent],
                    ),
                    shadows: [
                      BoxShadow(
                        color: rim.withOpacity(.28),
                        blurRadius: 5,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Text(
                    'LV $levelText',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 8 : 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .25,
                      shadows: const [
                        Shadow(color: Colors.black54, blurRadius: 2),
                      ],
                    ),
                  ),
                ),
              ),
              Container(
                width: badgeSize,
                height: badgeSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(.92),
                  boxShadow: [
                    BoxShadow(
                      color: rim.withOpacity(.58),
                      blurRadius: 10,
                      spreadRadius: 1.5,
                    ),
                    BoxShadow(
                      color: Colors.white.withOpacity(.85),
                      blurRadius: 5,
                      spreadRadius: 1,
                    ),
                  ],
                ),
                child: CustomPaint(
                  painter: _ThreeDRewardPainter(
                    shape: emblemShape,
                    from: base,
                    to: middle,
                    rim: rim,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Tooltip(
      message: label,
      child: Container(
        width: width,
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [base, middle, accent],
          ),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: rim, width: compact ? 1.0 : 1.35),
          boxShadow: [
            BoxShadow(color: rim.withOpacity(.25), blurRadius: compact ? 4 : 6, offset: const Offset(0, 1)),
          ],
        ),
        child: Row(
          children: [
            Icon(marker, color: Colors.white, size: compact ? 12 : 14,
                shadows: const [Shadow(color: Colors.black54, blurRadius: 2)]),
            const Spacer(),
            Container(
              constraints: BoxConstraints(minWidth: compact ? 20 : 23),
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: rim.withOpacity(.95), width: .8),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(.18), blurRadius: 2, offset: const Offset(0, 1))],
              ),
              child: Text(
                '$level',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: compact ? 8 : 9, fontWeight: FontWeight.w900,
                    shadows: const [Shadow(color: Colors.black54, blurRadius: 2)]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _levelProgressCard({
    required String label,
    required int level,
    required int exp,
    required List<Map<String, dynamic>> rows,
    required Color accent,
  }) {
    final currentRow = rows.firstWhere(
      (row) => (row['level'] as num?)?.toInt() == level,
      orElse: () => <String, dynamic>{},
    );
    final nextRow = rows.firstWhere(
      (row) => (row['level'] as num?)?.toInt() == level + 1,
      orElse: () => <String, dynamic>{},
    );
    final currentThreshold = level == 1
        ? 0
        : ((currentRow['required_exp'] as num?)?.toInt() ?? 0);
    final nextThreshold = (nextRow['required_exp'] as num?)?.toInt();
    final progress = nextThreshold == null
        ? 1.0
        : ((exp - currentThreshold) / (nextThreshold - currentThreshold).clamp(1, 1 << 62)).clamp(0.0, 1.0).toDouble();
    final nextText = nextThreshold == null
        ? 'MAX LEVEL'
        : 'Next: Level ${level + 1} at ${_formatLevelExp(nextThreshold)} EXP';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withOpacity(.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('$label  $level', style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800, fontSize: 11))),
            Text('${_formatLevelExp(exp)} EXP', style: TextStyle(color: accent, fontWeight: FontWeight.w900, fontSize: 10)),
          ]),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: accent.withOpacity(.13),
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ),
          const SizedBox(height: 4),
          Text(nextText, style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 9, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  String _formatLevelExp(int value) {
    final digits = value.toString();
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }

  void _openLevelDetails() {
    final currentLevel = ((profile['wealth_level'] as num?)?.toInt() ?? 1).clamp(1, 100);
    final currentExp = (profile['wealth_exp'] as num?)?.toInt() ?? 0;
    final currentTalentLevel = ((profile['talent_level'] as num?)?.toInt() ?? 1).clamp(1, 50);
    final currentTalentExp = (profile['talent_exp'] as num?)?.toInt() ?? 0;
    final rows = List<Map<String, dynamic>>.from(userLevelRows)
      ..sort((a, b) => ((a['level'] as num?)?.toInt() ?? 0)
          .compareTo((b['level'] as num?)?.toInt() ?? 0));
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true,
      backgroundColor: ZoonlTheme.background,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * .88,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: ZoonlTheme.border, borderRadius: BorderRadius.circular(4)))),
              const SizedBox(height: 12),
              const Text('USER LEVEL 1–100', textAlign: TextAlign.center, style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w900, fontSize: 16)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(color: const Color(0xFFECE3F5), borderRadius: BorderRadius.circular(13), border: Border.all(color: const Color(0xFFD8C6EB))),
                child: Row(children: [
                  const Icon(Icons.workspace_premium_rounded, color: Color(0xFFB69ACF), size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Current User Level  $currentLevel', style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800, fontSize: 13))),
                  Text('$currentExp EXP', style: const TextStyle(color: ZoonlTheme.textSecondary, fontWeight: FontWeight.w700, fontSize: 11)),
                ]),
              ),
              _levelProgressCard(
                label: 'USER LEVEL',
                level: currentLevel,
                exp: currentExp,
                rows: rows,
                accent: const Color(0xFF8B5CF6),
              ),
              const SizedBox(height: 9),
              Expanded(
                child: ListView(
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 7),
                      child: Text('USER / WEALTH LEVEL 1–100', style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w900, fontSize: 12)),
                    ),
                    if (rows.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('User level records are not available from Supabase.', style: TextStyle(color: ZoonlTheme.textSecondary)))
                    else ...rows.map((row) {
                      final level = (row['level'] as num?)?.toInt() ?? 0;
                      final requiredExp = (row['required_exp'] as num?)?.toInt() ?? 0;
                      final title = (row['title'] ?? row['tier_name'] ?? 'Level $level').toString();
                      final active = level == currentLevel;
                      final milestone = row['is_milestone'] == true;
                      final badgeColors = _levelBadgeColors(row);
                      final badgeBorder = _levelHexColor(row['badge_border'], const Color(0xFFE8D4AE));
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                        decoration: BoxDecoration(
                          color: active ? const Color(0xFFECE3F5) : Colors.white,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: active ? const Color(0xFFB69ACF) : ZoonlTheme.border, width: active ? 1.5 : .8),
                        ),
                        child: Row(children: [
                          _levelSticker(label: title, level: level, colors: badgeColors, rim: badgeBorder, marker: milestone ? Icons.stars_rounded : Icons.workspace_premium_rounded, compact: true),
                          const SizedBox(width: 8),
                          Expanded(child: Text('${row['tier_name'] ?? 'User Level'}${milestone ? '  •  MILESTONE' : ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 9, fontWeight: FontWeight.w700))),
                          Text('$requiredExp EXP', style: const TextStyle(color: ZoonlTheme.textPrimary, fontSize: 9, fontWeight: FontWeight.w800)),
                          if (active) const Padding(padding: EdgeInsets.only(left: 5), child: Icon(Icons.check_circle_rounded, color: Color(0xFF9A7AC1), size: 15)),
                        ]),
                      );
                    }),
                    const SizedBox(height: 10),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 7, top: 2),
                      child: Text('TALENT / CROWN LEVEL 1–50', style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w900, fontSize: 12)),
                    ),
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: const Color(0xFFF4DCE7), borderRadius: BorderRadius.circular(11), border: Border.all(color: const Color(0xFFE9B9D1))),
                      child: Row(children: [
                        Icon(_talentShapeIcon(talentTierData['shape']?.toString() ?? 'heart'), color: _levelHexColor(talentTierData['pill_color'], const Color(0xFFC81E4E))),
                        const SizedBox(width: 8),
                        Expanded(child: Text('Current ${talentTierData['name'] ?? 'Talent'}  $currentTalentLevel', style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800, fontSize: 11))),
                        Text('$currentTalentExp EXP', style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 9, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                    _levelProgressCard(
                      label: 'TALENT / CROWN',
                      level: currentTalentLevel,
                      exp: currentTalentExp,
                      rows: talentLevelRows,
                      accent: const Color(0xFFC81E4E),
                    ),
                    if (talentLevelRows.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('Talent level records are not available from Supabase.', style: TextStyle(color: ZoonlTheme.textSecondary)))
                    else ...talentLevelRows.map((row) {
                      final level = (row['level'] as num?)?.toInt() ?? 1;
                      final tier = (row['tier'] as num?)?.toInt() ?? 1;
                      final requiredExp = (row['required_exp'] as num?)?.toInt() ?? 0;
                      final design = talentTierRows.firstWhere((item) => (item['tier'] as num?)?.toInt() == tier, orElse: () => <String, dynamic>{});
                      final active = level == currentTalentLevel;
                      final shape = (design['shape'] ?? 'heart').toString();
                      final from = _levelHexColor(design['gradient_from'], const Color(0xFFFB7185));
                      final to = _levelHexColor(design['gradient_to'], const Color(0xFFE11D48));
                      final rim = _levelHexColor(design['rim_color'], const Color(0xFFFDE047));
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                        decoration: BoxDecoration(color: active ? const Color(0xFFF4DCE7) : Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: active ? rim : ZoonlTheme.border, width: active ? 1.5 : .8)),
                        child: Row(children: [
                          _levelSticker(label: (design['name'] ?? 'Talent').toString(), level: level, colors: [from, to], rim: rim, marker: _talentShapeIcon(shape), compact: true, threeD: true, shape: shape),
                          const SizedBox(width: 8),
                          Expanded(child: Text('Tier $tier  •  $shape', style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 9, fontWeight: FontWeight.w700))),
                          Text('$requiredExp EXP', style: const TextStyle(color: ZoonlTheme.textPrimary, fontSize: 9, fontWeight: FontWeight.w800)),
                          if (active) const Padding(padding: EdgeInsets.only(left: 5), child: Icon(Icons.check_circle_rounded, color: Color(0xFFB91C1C), size: 15)),
                        ]),
                      );
                    }),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
  Widget _levelPill(String label, dynamic level, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(color: color.withOpacity(.16), borderRadius: BorderRadius.circular(18), border: Border.all(color: color.withOpacity(.8))),
    child: Text('$label  ${level.toString()}', style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12)),
  );

  Widget _stat(String label, int value) => Column(children: [
    Text('$value', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
    Text(label, style: const TextStyle(color: Colors.white70)),
  ]);
  Widget _balanceCard(String label, dynamic value, Color color) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      gradient: const LinearGradient(
        colors: [Color(0xFFFFF3C4), Color(0xFFFFD978), Color(0xFFFFE9A6)],
      ),
      border: Border.all(color: const Color(0xFFD69A28), width: 1.2),
      boxShadow: const [
        BoxShadow(color: Color(0x337B5812), blurRadius: 12, offset: Offset(0, 4)),
      ],
    ),
    child: Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [Color(0xFFFFF9D8), Color(0xFFE6A82E)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: const Color(0xFFB87913), width: 1.4),
          ),
          child: const Icon(Icons.monetization_on_rounded,
              color: Color(0xFF8A570B), size: 31),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$label BALANCE',
                  style: const TextStyle(
                    color: Color(0xFF80520D),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                  )),
              const SizedBox(height: 2),
              Text(value.toString(),
                  style: const TextStyle(
                    color: Color(0xFF49300C),
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                  )),
            ],
          ),
        ),
        const Text('COINS',
            style: TextStyle(
              color: Color(0xFF80520D),
              fontSize: 11,
              fontWeight: FontWeight.w900,
            )),
      ],
    ),
  );
  Widget _section(String title) => Padding(padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(title, style: const TextStyle(color: Color(0xFFBFA8F2), fontSize: 15, fontWeight: FontWeight.bold)));
}


class ZoonlCosmeticCatalogScreen extends StatefulWidget {
  const ZoonlCosmeticCatalogScreen({
    super.key,
    required this.bagOnly,
    this.ownerManagement = false,
    this.initialCategory = 'ALL',
  });
  final bool bagOnly;
  final bool ownerManagement;
  final String initialCategory;

  @override
  State<ZoonlCosmeticCatalogScreen> createState() => _ZoonlCosmeticCatalogScreenState();
}

class _ZoonlCosmeticCatalogScreenState extends State<ZoonlCosmeticCatalogScreen> {
  final SupabaseClient db = Supabase.instance.client;
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  late String category = widget.initialCategory;
  bool busy = false;
  bool isOwner = false;

  List<String> get categories {
    final types = <String>{
      'PROFILE_BG',
      'AVATAR_FRAME',
      'ENTRY_EFFECT',
      'ID_BADGE',
      'CHAT_BUBBLE',
      ...items
          .map((item) => (item['item_type'] ?? '').toString().trim())
          .where((type) => type.isNotEmpty),
    }.toList();
    types.sort();
    return <String>['ALL', ...types];
  }

  String _categoryLabel(String value) {
    switch (value) {
      case 'ALL': return 'All';
      case 'PROFILE_BG': return 'Profile Background';
      case 'AVATAR_FRAME': return 'Avatar Frame';
      case 'ENTRY_EFFECT': return 'Entry';
      case 'ID_BADGE': return 'ID Badge';
      case 'CHAT_BUBBLE': return 'Chat Bubble';
      default: return value.replaceAll('_', ' ');
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final userId = db.auth.currentUser?.id;
    if (userId == null) {
      setState(() { loading = false; error = 'Please sign in again.'; });
      return;
    }
    setState(() { loading = true; error = null; });
    try {
      if (widget.ownerManagement) {
        isOwner = await db.rpc('is_zoonl_owner') == true;
        if (!isOwner) {
          throw StateError('Owner verification failed. Store controls are locked.');
        }
      }
      if (widget.bagOnly) {
        final owned = await db.from('zoonl_live_user_baggage')
            .select('zoonl_item_code,item_type,is_equipped,expires_at')
            .eq('user_id', userId)
            .eq('project_name', 'ZOONL LIVE')
            .order('created_at', ascending: false);
        final codes = owned.map((row) => row['zoonl_item_code'].toString()).toSet().toList();
        if (codes.isEmpty) {
          items = <Map<String, dynamic>>[];
        } else {
          final catalog = await db.from('zoonl_live_cosmetics')
              .select('zoonl_item_code,zoonl_item_name,item_type,media_url,sound_fx,color_theme_hex,coin_price,min_level_req,is_active,sort_order')
              .eq('project_name', 'ZOONL LIVE')
              .inFilter('zoonl_item_code', codes)
              .order('sort_order');
          final byCode = <String, Map<String, dynamic>>{
            for (final row in catalog) row['zoonl_item_code'].toString(): Map<String, dynamic>.from(row)
          };
          items = owned.map((row) {
            final item = byCode[row['zoonl_item_code'].toString()] ?? <String, dynamic>{
              'zoonl_item_code': row['zoonl_item_code'],
              'zoonl_item_name': row['zoonl_item_code'],
              'item_type': row['item_type'],
            };
            return <String, dynamic>{...item, 'is_equipped': row['is_equipped'], 'expires_at': row['expires_at']};
          }).toList();
        }
      } else {
        var query = db.from('zoonl_live_cosmetics')
            .select('zoonl_item_code,zoonl_item_name,item_type,media_url,sound_fx,color_theme_hex,coin_price,min_level_req,is_active,sort_order')
            .eq('project_name', 'ZOONL LIVE');
        if (!widget.ownerManagement) query = query.eq('is_active', true);
        final catalog = await query.order('sort_order');
        items = List<Map<String, dynamic>>.from(catalog);
      }
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _changePrice(Map<String, dynamic> item) async {
    if (!isOwner || busy) return;
    final controller = TextEditingController(
      text: (item['coin_price'] ?? 0).toString(),
    );
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Set price • ${item['zoonl_item_name'] ?? 'Store item'}'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Coin price',
            prefixIcon: Icon(Icons.monetization_on_rounded),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = int.tryParse(controller.text.trim());
              if (parsed == null || parsed < 0) return;
              Navigator.pop(dialogContext, parsed);
            },
            child: const Text('Save price'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    setState(() => busy = true);
    try {
      final result = await db.rpc(
        'owner_set_zoonl_cosmetic_price',
        params: {
          'p_item_code': item['zoonl_item_code'].toString(),
          'p_coin_price': value,
        },
      );
      final response = result is Map
          ? Map<String, dynamic>.from(result)
          : <String, dynamic>{};
      if (response['success'] != true) {
        throw StateError(response['message']?.toString() ?? 'Price was not saved.');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Store price updated.')),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Price update failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggleStoreVisibility(Map<String, dynamic> item) async {
    if (!isOwner || busy) return;
    final code = item['zoonl_item_code'].toString();
    final publish = item['is_active'] != true;
    setState(() => busy = true);
    try {
      await db.from('zoonl_live_cosmetics')
          .update({'is_active': publish})
          .eq('project_name', 'ZOONL LIVE')
          .eq('zoonl_item_code', code);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(publish ? 'Item published in Store.' : 'Item hidden from public Store.')),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Store visibility update failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _itemAction(Map<String, dynamic> item) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final code = item['zoonl_item_code'].toString();
      final result = await db.rpc(
        widget.bagOnly ? 'equip_zoonl_cosmetic' : 'buy_zoonl_cosmetic',
        params: {'p_item_code': code},
      );
      final response = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
      if (response['success'] != true) {
        throw StateError(response['message']?.toString() ?? 'The server did not confirm the action.');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(widget.bagOnly ? 'Item equipped.' : 'Item added to My Bag.'),
      ));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not complete: $e')),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = category == 'ALL'
        ? items
        : items.where((item) => item['item_type'] == category).toList();
    return Scaffold(
      backgroundColor: ZoonlTheme.background,
      appBar: AppBar(
        title: Text(widget.ownerManagement
            ? 'Store Management'
            : widget.bagOnly ? 'My Bag' : 'ZOONL Store'),
        actions: [IconButton(onPressed: loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (!widget.bagOnly)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  widget.ownerManagement
                      ? 'Manage Supabase catalogue items. New records appear automatically in their matching folder.'
                      : 'Live catalogue from Supabase. New items appear automatically in their matching folder.',
                  style: const TextStyle(color: ZoonlTheme.textSecondary),
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: categories.map((value) => Padding(
                padding: const EdgeInsets.only(right: 7),
                child: ChoiceChip(
                  label: Text(_categoryLabel(value)),
                  selected: category == value,
                  onSelected: (_) => setState(() => category = value),
                ),
              )).toList()),
            ),
            const SizedBox(height: 12),
            if (loading) const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ) else if (error != null)
              Column(children: [
                Text(error!, style: const TextStyle(color: Colors.redAccent)),
                TextButton(onPressed: _load, child: const Text('Retry')),
              ])
            else if (visible.isEmpty)
              Padding(
                padding: const EdgeInsets.all(36),
                child: Center(child: Text(
                  widget.bagOnly ? 'Your bag is empty.' : 'No active catalogue items in this category.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: ZoonlTheme.textSecondary),
                )),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visible.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2, childAspectRatio: .76, crossAxisSpacing: 10, mainAxisSpacing: 10,
                ),
                itemBuilder: (context, index) {
                  final item = visible[index];
                  final url = (item['media_url'] ?? '').toString();
                  final equipped = item['is_equipped'] == true;
                  final mediaMissing = item['item_type'] == 'PROFILE_BG' && url.isEmpty;
                  final title = (item['zoonl_item_name'] ?? item['zoonl_item_code'] ?? 'ZOONL Item').toString();
                  return Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFDCCFF4)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(
                        child: Container(
                          color: const Color(0xFFF2EDFA),
                          child: url.startsWith('http')
                              ? Image.network(url, fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported_outlined, size: 42, color: Colors.black38))
                              : Icon(
                                  item['item_type'] == 'ENTRY_EFFECT'
                                      ? Icons.directions_run_rounded
                                      : Icons.auto_awesome,
                                  size: 42,
                                  color: const Color(0xFF9874C9),
                                ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w800, fontSize: 12)),
                          const SizedBox(height: 3),
                          Text((item['item_type'] ?? '').toString().replaceAll('_', ' '),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 10)),
                          const SizedBox(height: 4),
                          Text(
                            'Level ${item['min_level_req'] ?? 1} required',
                            style: const TextStyle(color: ZoonlTheme.textSecondary, fontSize: 9),
                          ),
                          const SizedBox(height: 7),
                          if (widget.ownerManagement && isOwner) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: busy ? null : () => _changePrice(item),
                                    icon: const Icon(Icons.edit_rounded, size: 15),
                                    label: const Text('Price'),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: FilledButton.tonalIcon(
                                    onPressed: busy ? null : () => _toggleStoreVisibility(item),
                                    icon: Icon(item['is_active'] == true
                                        ? Icons.visibility_off_rounded
                                        : Icons.publish_rounded, size: 15),
                                    label: Text(item['is_active'] == true ? 'Hide' : 'Publish'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item['is_active'] == true ? 'PUBLIC IN STORE' : 'HIDDEN FROM STORE',
                              style: TextStyle(
                                color: item['is_active'] == true ? Colors.green.shade700 : Colors.red.shade700,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ] else
                            SizedBox(
                              width: double.infinity,
                              child: widget.bagOnly
                                  ? OutlinedButton(
                                      onPressed: busy || equipped || mediaMissing ? null : () => _itemAction(item),
                                      child: Text(equipped ? 'Equipped' : mediaMissing ? 'Design pending' : 'Equip'),
                                    )
                                  : FilledButton.icon(
                                      onPressed: busy || mediaMissing ? null : () => _itemAction(item),
                                      icon: const Icon(Icons.monetization_on_rounded),
                                      label: Text(mediaMissing
                                          ? 'Design pending'
                                          : (item['coin_price'] as num? ?? 0) <= 0
                                              ? 'GET FREE'
                                              : (item['coin_price'] ?? 0).toString()),
                                    ),
                            ),
                        ]),
                      ),
                    ]),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ThreeDRewardPainter extends CustomPainter {
  const _ThreeDRewardPainter({
    required this.shape,
    required this.from,
    required this.to,
    required this.rim,
  });

  final String shape;
  final Color from;
  final Color to;
  final Color rim;

  Path _symbolPath(String kind) {
    if (kind == 'heart') {
      return Path()
        ..moveTo(50, 82)
        ..cubicTo(42, 75, 12, 53, 12, 31)
        ..cubicTo(12, 8, 40, 5, 50, 25)
        ..cubicTo(60, 5, 88, 8, 88, 31)
        ..cubicTo(88, 53, 58, 75, 50, 82)
        ..close();
    }
    if (kind == 'diamond') {
      return Path()
        ..moveTo(50, 5)
        ..lineTo(88, 35)
        ..lineTo(50, 91)
        ..lineTo(12, 35)
        ..close();
    }
    return Path()
      ..moveTo(9, 28)
      ..lineTo(27, 43)
      ..lineTo(39, 13)
      ..lineTo(51, 42)
      ..lineTo(68, 10)
      ..lineTo(75, 43)
      ..lineTo(92, 27)
      ..lineTo(84, 78)
      ..lineTo(17, 78)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 100;
    canvas.save();
    canvas.scale(scale, scale);

    const center = Offset(50, 50);
    canvas.drawCircle(center.translate(0, 3), 47, Paint()
      ..color = const Color(0x77000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawCircle(center, 46, Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFFFFF), Color(0xFFFFDFA0), Color(0xFF8A4B22)],
      ).createShader(const Rect.fromLTWH(4, 4, 92, 92)));
    canvas.drawCircle(center, 40, Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [from.withValues(alpha: .98), to, to.withValues(alpha: .88)],
      ).createShader(const Rect.fromLTWH(10, 10, 80, 80)));
    canvas.drawCircle(center, 36, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = rim.withValues(alpha: .9));

    final symbol = _symbolPath(shape);
    final matrix = Matrix4.identity()
      ..translate(12.0, 9.0)
      ..scale(.76, .76);
    final path = symbol.transform(matrix.storage);

    canvas.drawPath(path.shift(const Offset(0, 7)), Paint()
      ..color = const Color(0xFF28131D));
    canvas.drawPath(path, Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFFFFFFFF),
          from.withValues(alpha: .98),
          to,
          Color.lerp(to, Colors.black, .30)!,
        ],
        stops: const [0, .24, .68, 1],
      ).createShader(path.getBounds()));
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round
      ..color = rim);

    canvas.save();
    canvas.clipPath(path);
    final bounds = path.getBounds();
    final facet = Path()
      ..moveTo(bounds.left, bounds.top + bounds.height * .35)
      ..lineTo(bounds.center.dx, bounds.top)
      ..lineTo(bounds.center.dx - 2, bounds.center.dy)
      ..close();
    canvas.drawPath(facet, Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFFFFFF), Color(0x22FFFFFF)],
      ).createShader(bounds));
    final lowerFacet = Path()
      ..moveTo(bounds.center.dx, bounds.center.dy)
      ..lineTo(bounds.right, bounds.top + bounds.height * .34)
      ..lineTo(bounds.center.dx, bounds.bottom)
      ..close();
    canvas.drawPath(lowerFacet, Paint()
      ..color = Colors.white.withValues(alpha: .17));
    canvas.restore();

    canvas.drawCircle(const Offset(29, 23), 3.2, Paint()
      ..color = Colors.white.withValues(alpha: .9));
    canvas.drawCircle(const Offset(34, 19), 1.3, Paint()
      ..color = Colors.white.withValues(alpha: .8));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ThreeDRewardPainter oldDelegate) =>
      shape != oldDelegate.shape ||
      from != oldDelegate.from ||
      to != oldDelegate.to ||
      rim != oldDelegate.rim;
}
