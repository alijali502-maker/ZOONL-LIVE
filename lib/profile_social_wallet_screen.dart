import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'profile_edit_screen.dart';
import 'svip_store_screen.dart';
import 'social_screens.dart';
import 'core/zoonl_theme.dart';
import 'agency_host_portals_screen.dart';
import 'official_agency_directory_screen.dart';
import 'earnings_screen.dart';
import 'receiver_round_level_screen.dart';
import 'user_level_design_screen.dart';
import 'role_portals_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'widgets/zoonl_user_level_sticker.dart';
import 'widgets/zoonl_topup_offer_banner.dart';
import 'widgets/zoonl_official_role_badge.dart';

class ProfileSocialWalletScreen extends StatefulWidget {
  final bool openTopupOnStart;
  const ProfileSocialWalletScreen({super.key, this.openTopupOnStart = false});

  @override
  State<ProfileSocialWalletScreen> createState() => _ProfileSocialWalletScreenState();
}

class _ProfileSocialWalletScreenState extends State<ProfileSocialWalletScreen> {
  final SupabaseClient db = Supabase.instance.client;
  bool loading = true;
  bool isOwner = false;
  String? error;
  Map<String, dynamic> profile = {};
  Map<String, dynamic> publicProfile = {};
  Map<String, dynamic> wallet = {};
  Map<String, dynamic> topupBadge = {};
  Map<String, dynamic> officialRoleBadges = <String, dynamic>{};
  double coinsPerUsd = 4500.0;
  Map<String, dynamic> _topupOffer = <String, dynamic>{};
  Map<String, dynamic> dailyStar = {};
  List<Map<String, dynamic>> dailyStarRecords = <Map<String, dynamic>>[];
  Map<String, dynamic> talentLevelData = {};
  List<Map<String, dynamic>> userLevelRows = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> talentLevelRows = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> talentTierRows = <Map<String, dynamic>>[];
  Map<String, dynamic> talentTierData = {};
  Map<String, dynamic> svipMembership = {};
  Map<String, dynamic> vvipMembership = {};
  Timer? _svipExpiryTimer;
  Timer? _vvipExpiryTimer;
  Timer? _dailyStarResetTimer;
  RealtimeChannel? _dailyStarChannel;
  RealtimeChannel? _walletChannel;
  String profileFrameUrl = '';
  bool _profileThemeEnabled = false;
  String _profileThemeEffectId = '';
  static const String _defaultProfileDpFrameUrl = 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Profile%20frame%20live%20broad/1797410918202.png';
  static const String _defaultProfileOuterFrameUrl = 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Profile%20frame%20live%20broad/1797410727033.png';
  static const String _profileInnerThemeFrameUrl = 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Profile%20frame%20live%20broad/1797410705979.png';
  List<Map<String, dynamic>> followers = [];
  List<Map<String, dynamic>> following = [];
  List<Map<String, dynamic>> friends = [];
  List<Map<String, dynamic>> channels = [];
  List<Map<String, dynamic>> requests = [];
  List<Map<String, dynamic>> requestSenders = [];
  Set<String> followingIds = <String>{};
  String selectedList = 'Followers';

  String get uid => db.auth.currentUser?.id ?? '';

  Future<void> _loadProfileThemeState() async {
    if (uid.isEmpty) return;
    try {
      final effect = await db.from('profile_visual_effect_catalog')
          .select('id').eq('effect_type', 'PROFILE_THEME_FRAME')
          .eq('is_active', true).maybeSingle();
      final effectId = effect?['id']?.toString() ?? '';
      if (effectId.isEmpty) return;
      final enabled = await db.from('user_profile_visuals')
          .select('id').eq('user_id', uid).eq('effect_id', effectId)
          .eq('is_enabled', true).maybeSingle();
      if (!mounted) return;
      setState(() {
        _profileThemeEffectId = effectId;
        _profileThemeEnabled = enabled != null;
      });
    } catch (_) {
      // Profile theme remains optional; the permanent frame still renders.
    }
  }

  Future<void> _toggleProfileTheme() async {
    if (uid.isEmpty || _profileThemeEffectId.isEmpty) {
      _message('Profile theme is temporarily unavailable.');
      return;
    }
    final wasEnabled = _profileThemeEnabled;
    setState(() => _profileThemeEnabled = !wasEnabled);
    try {
      final existing = await db.from('user_profile_visuals')
          .select('id').eq('user_id', uid)
          .eq('effect_id', _profileThemeEffectId).maybeSingle();
      if (wasEnabled) {
        if (existing != null) {
          await db.from('user_profile_visuals').delete().eq('id', existing['id']);
        }
      } else if (existing == null) {
        await db.from('user_profile_visuals').insert({
          'user_id': uid,
          'effect_id': _profileThemeEffectId,
          'is_enabled': true,
        });
      } else {
        await db.from('user_profile_visuals').update({'is_enabled': true})
            .eq('id', existing['id']);
      }
    } catch (error) {
      if (mounted) setState(() => _profileThemeEnabled = wasEnabled);
      _message('Profile theme could not be saved: $error');
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
    _loadProfileThemeState();
    _loadOfficialRoleBadges();
    if (widget.openTopupOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openTopUpOptions();
      });
    }
    _scheduleDailyStarReset();
    if (uid.isNotEmpty) {
      _dailyStarChannel = db
          .channel('profile-daily-star-$uid')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'broadcaster_daily_stars',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'broadcaster_id', value: uid),
            callback: (_) => unawaited(_refreshDailyStarData()),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'broadcaster_daily_stars',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'broadcaster_id', value: uid),
            callback: (_) => unawaited(_refreshDailyStarData()),
          )
          .subscribe();
    }
    if (uid.isNotEmpty) {
      _walletChannel = db
          .channel('profile-wallet-$uid')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'wallets',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid),
            callback: (_) => unawaited(_refreshWallet()),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'wallets',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid),
            callback: (_) => unawaited(_refreshWallet()),
          )
          .subscribe();
    }
  }

  Future<void> _refreshWallet() async {
    if (uid.isEmpty) return;
    try {
      final row = await db.from('wallets').select().eq('user_id', uid).maybeSingle();
      if (!mounted) return;
      setState(() => wallet = Map<String, dynamic>.from(row ?? {}));
    } catch (_) {
      // Keep the last verified balance visible if realtime refresh is unavailable.
    }
  }

  void _scheduleDailyStarReset() {
    _dailyStarResetTimer?.cancel();
    final now = DateTime.now().toUtc();
    final nextMidnight = DateTime.utc(now.year, now.month, now.day + 1);
    _dailyStarResetTimer = Timer(nextMidnight.difference(now) + const Duration(seconds: 1), () async {
      if (!mounted) return;
      await _refreshDailyStarData();
      _scheduleDailyStarReset();
    });
  }

  Future<void> _refreshDailyStarData() async {
    final userId = uid;
    if (userId.isEmpty) return;
    try {
      final todayUtc = DateTime.now().toUtc().toIso8601String().substring(0, 10);
      final starRow = await db.from('broadcaster_daily_stars')
          .select('total_coins,current_star,day_utc')
          .eq('broadcaster_id', userId)
          .eq('day_utc', todayUtc)
          .maybeSingle();
      final historyRows = await db.from('daily_star_gift_records')
          .select('gift_name,sender_name,coins_spent,total_coins_after,star_after,bonus_diamonds,day_utc,created_at')
          .eq('broadcaster_id', userId)
          .order('created_at', ascending: false)
          .limit(100);
      if (!mounted) return;
      setState(() {
        dailyStar = Map<String, dynamic>.from(starRow ?? {});
        dailyStarRecords = List<Map<String, dynamic>>.from(historyRows);
      });
    } catch (_) {
      // Keep the current profile visible if the midnight refresh is unavailable.
    }
  }

  Future<void> _loadOfficialRoleBadges() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final result = await db.rpc('get_public_profile_official_badges', params: {'p_user_id': uid});
      if (!mounted) return;
      setState(() => officialRoleBadges = result is Map
          ? Map<String, dynamic>.from(result) : <String, dynamic>{});
    } catch (_) {}
  }

  Future<void> _load() async {
    if (uid.isEmpty) {
      setState(() { loading = false; error = 'Please sign in again.'; });
      return;
    }
    if (profile.isEmpty && publicProfile.isEmpty) {
      setState(() { loading = true; error = null; });
    } else {
      setState(() { error = null; });
    }
    try {
      // Fetch independent profile data together instead of serial network waits.
      final initialRows = await Future.wait<dynamic>([
        db.from('profiles').select().eq('id', uid).maybeSingle(),
        db.from('user_public_profiles').select().eq('user_id', uid).maybeSingle(),
        db.from('room_live_sessions').select('room_id')
            .eq('session_status', 'live')
            .gte('last_heartbeat_at', DateTime.now().toUtc()
                .subtract(const Duration(seconds: 90)).toIso8601String()),
        (() async {
          try { return await db.rpc('get_public_zoonl_coin_rate'); }
          catch (_) { return null; }
        })(),
        db.rpc('get_public_topup_agent_badge', params: {'p_user_id': uid}),
        db.from('wallets').select().eq('user_id', uid).maybeSingle(),
        db.from('user_prime_memberships')
            .select('id,prime_tier_id,started_at,expires_at,is_active')
            .eq('user_id', uid).inFilter('prime_tier_id', [4, 6, 7, 8, 9])
            .eq('is_active', true)
            .gt('expires_at', DateTime.now().toUtc().toIso8601String())
            .order('expires_at', ascending: false),
        db.from('user_follows').select('follower_id').eq('following_id', uid),
        db.from('user_follows').select('following_id').eq('follower_id', uid),
        db.from('manual_topup_payment_channels').select().eq('is_active', true),
        db.from('friend_requests').select().eq('receiver_id', uid).eq('status', 'pending'),
        (() async {
          try { return await db.rpc('is_zoonl_owner'); }
          catch (_) { return false; }
        })(),
        (() async {
          try { return await db.rpc('get_public_zoonl_topup_offer'); }
          catch (_) { return null; }
        })(),
      ]);
      final profileRow = initialRows[0] as Map<String, dynamic>?;
      final publicRow = initialRows[1] as Map<String, dynamic>?;
      final activeSessions = initialRows[2] as List;
      final rateRaw = initialRows[3];
      final badgeRaw = initialRows[4];
      final walletRow = initialRows[5] as Map<String, dynamic>?;
      final premiumRows = initialRows[6] as List;
      final followerRows = initialRows[7] as List;
      final followingRows = initialRows[8] as List;
      final channelRows = initialRows[9] as List;
      final requestRows = initialRows[10] as List;
      final loadedOwner = initialRows[11] == true;
      final loadedOffer = initialRows[12] is Map
          ? Map<String, dynamic>.from(initialRows[12] as Map)
          : <String, dynamic>{};
      double loadedCoinRate = coinsPerUsd;
      if (rateRaw is Map) {
        loadedCoinRate = (rateRaw['coins_per_usd'] as num?)?.toDouble() ?? loadedCoinRate;
      }
      final loadedTopupBadge = badgeRaw is Map
          ? Map<String, dynamic>.from(badgeRaw)
          : <String, dynamic>{};
      final liveHeartbeatCutoff = DateTime.now().toUtc()
          .subtract(const Duration(seconds: 90)).toIso8601String();
      final activeRoomIds = activeSessions
          .map((row) => (row as Map)['room_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();
      final activeLiveRoom = activeRoomIds.isEmpty
          ? null
          : await db.from('live_rooms')
              .select('id')
              .eq('owner_id', uid)
              .eq('is_live', true)
              .inFilter('id', activeRoomIds)
              .limit(1)
              .maybeSingle();
      Map<String, dynamic> loadedDailyStar = <String, dynamic>{};
      List<Map<String, dynamic>> loadedDailyStarRecords = <Map<String, dynamic>>[];
      try {
        final starRows = await db.from('broadcaster_daily_stars')
            .select('total_coins,current_star,day_utc')
            .eq('broadcaster_id', uid)
            .eq('day_utc', DateTime.now().toUtc().toIso8601String().substring(0, 10))
            .maybeSingle();
        loadedDailyStar = Map<String, dynamic>.from(starRows ?? {});
        final historyRows = await db.from('daily_star_gift_records')
            .select('gift_name,sender_name,coins_spent,total_coins_after,star_after,bonus_diamonds,day_utc,created_at')
            .eq('broadcaster_id', uid)
            .order('created_at', ascending: false);
        loadedDailyStarRecords = List<Map<String, dynamic>>.from(historyRows);
      } catch (_) {
        // Star history is optional presentation data and must not block Profile.
      }
      Map<String, dynamic>? svipRow;
      Map<String, dynamic>? vvipRow;
      for (final row in List<Map<String, dynamic>>.from(premiumRows)) {
        final tierId = (row['prime_tier_id'] as num?)?.toInt();
        if (tierId == 4 || tierId == 6) {
          svipRow ??= row;
        } else if (tierId == 7 || tierId == 8 || tierId == 9) {
          vvipRow ??= row;
        }
      }
      final talentRow = await db.from('talent_levels').select('level,tier,required_exp,required_coins').eq('level', profileRow?['talent_level'] ?? 1).maybeSingle();
      List<Map<String, dynamic>> loadedUserLevelRows = <Map<String, dynamic>>[];
      List<Map<String, dynamic>> loadedTalentLevelRows = <Map<String, dynamic>>[];
      List<Map<String, dynamic>> loadedTalentTierRows = <Map<String, dynamic>>[];
      Map<String, dynamic> loadedTalentTier = <String, dynamic>{};
      try {
        final levelRows = await db.from('user_levels').select().order('level', ascending: true);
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
      profileFrameUrl = loadedFrameUrl.isNotEmpty ? loadedFrameUrl : _defaultProfileDpFrameUrl;
      profile = Map<String, dynamic>.from(profileRow ?? {});
      final uploadedBackground = (profile['profile_background_url'] ?? '').toString();
      if (uploadedBackground.isEmpty && equippedBackgroundUrl.startsWith('http')) {
        profile['profile_background_url'] = equippedBackgroundUrl;
      }
      publicProfile = Map<String, dynamic>.from(publicRow ?? {});
      publicProfile['is_live'] = activeLiveRoom != null;
      wallet = Map<String, dynamic>.from(walletRow ?? {});
       topupBadge = loadedTopupBadge;
       isOwner = loadedOwner;
       coinsPerUsd = loadedCoinRate;
       _topupOffer = loadedOffer;
      dailyStar = loadedDailyStar;
      dailyStarRecords = loadedDailyStarRecords;
      svipMembership = Map<String, dynamic>.from(svipRow ?? {});
      vvipMembership = Map<String, dynamic>.from(vvipRow ?? {});
      _scheduleSvipExpiry();
      _scheduleVvipExpiry();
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
      final followerIds = followerRows.map((e) => e['follower_id'].toString()).toSet();
      final friendIds = followerIds.intersection(followingIds).toList();
      friends = await _profilesFor(friendIds);
    } catch (e) {
      // Keep an already-rendered profile visible if a background refresh fails.
      if (profile.isEmpty && publicProfile.isEmpty) error = e.toString();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _scheduleSvipExpiry() {
    _svipExpiryTimer?.cancel();
    final expiry = DateTime.tryParse(svipMembership['expires_at']?.toString() ?? '');
    if (expiry == null) return;
    final remaining = expiry.toUtc().difference(DateTime.now().toUtc());
    if (remaining <= Duration.zero) {
      svipMembership = {};
      return;
    }
    _svipExpiryTimer = Timer(remaining, () {
      if (mounted) setState(() => svipMembership = {});
    });
  }

  void _scheduleVvipExpiry() {
    _vvipExpiryTimer?.cancel();
    final expiry = DateTime.tryParse(vvipMembership['expires_at']?.toString() ?? '');
    if (expiry == null) return;
    final remaining = expiry.toUtc().difference(DateTime.now().toUtc());
    if (remaining <= Duration.zero) {
      vvipMembership = {};
      return;
    }
    _vvipExpiryTimer = Timer(remaining, () {
      if (mounted) setState(() => vvipMembership = {});
    });
  }

  @override
  void dispose() {
    _svipExpiryTimer?.cancel();
    _vvipExpiryTimer?.cancel();
    _dailyStarResetTimer?.cancel();
    final channel = _dailyStarChannel;
    if (channel != null) unawaited(db.removeChannel(channel).then<void>((_) {}));
    final walletChannel = _walletChannel;
    if (walletChannel != null) unawaited(db.removeChannel(walletChannel).then<void>((_) {}));
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _profilesFor(List<String> ids) async {
    if (ids.isEmpty) return [];
    final rows = await db.from('user_public_profiles').select('user_id,zoonl_id,username,display_name,avatar_url,bio').inFilter('user_id', ids);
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

  double _manualTopupBonusPercent(double amountUsd) {
    final baseCoins = (amountUsd * coinsPerUsd).round();
    final tiers = (_topupOffer['tiers'] is List ? _topupOffer['tiers'] as List : const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    if (_topupOffer['active'] != true || tiers.isEmpty) return 0;
    for (final tier in tiers.reversed) {
      final minCoins = (tier['min_coins'] as num?)?.toInt() ?? 0;
      if (baseCoins >= minCoins) return (tier['bonus_percent'] as num?)?.toDouble() ?? 0;
    }
    return 0;
  }

  String _walletLogoFor(String walletName) {
    final name = walletName.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (name.contains('easypaisa')) {
      return 'https://commons.wikimedia.org/wiki/Special:Redirect/file/Easypaisa_Digital_Bank_logo.png';
    }
    if (name.contains('jazzcash')) {
      return 'https://commons.wikimedia.org/wiki/Special:Redirect/file/JazzCash_logo_(2025).png';
    }
    if (name.contains('emoney') || name.contains('etisalatmoney')) {
      return 'https://fastly.mwm-storage.mwmcdn.com/raw_files/0d4f00cb-daa0-4e5d-b591-e0878abfe64f';
    }
    return '';
  }

  Future<void> _openTopUpOptions() async {
    const packages = <int>[3, 5, 10, 20, 50, 100, 150, 180, 200, 250, 300];
    final exchangeRates = <String, Map<String, dynamic>>{};
    try {
      final rows = await db.from('zoonl_currency_exchange_rates')
          .select('country_name,currency_code,currency_symbol,usd_rate');
      for (final row in rows) {
        final rate = Map<String, dynamic>.from(row);
        exchangeRates[(rate['country_name'] ?? '').toString()] = rate;
      }
    } catch (_) {
      // If the rates table is temporarily unavailable, do not show a guessed conversion.
    }
    final ownerCards = channels.where((card) {
      if (card['agency_id'] != null) return false;
      final method = (card['payment_method'] ?? '').toString().toUpperCase().replaceAll(' ', '_');
      if (method == 'BANK_TRANSFER') {
        return (card['bank_name'] ?? '').toString().trim().isNotEmpty &&
            (card['iban'] ?? '').toString().trim().isNotEmpty;
      }
      if (method == 'WALLET') {
        return (card['wallet_name'] ?? '').toString().trim().isNotEmpty &&
            (card['wallet_number'] ?? '').toString().trim().isNotEmpty;
      }
      return false;
    }).toList();
    final countries = ownerCards
        .map((card) => (card['country'] ?? '').toString().trim())
        .where((country) => country.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    int? selectedAmount;
    String? selectedCountry;
    String? selectedMethod;
    String? selectedCardId;
    XFile? receipt;
    bool submitting = false;
    bool submitted = false;
    String? statusMessage;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZoonlTheme.background,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final matchingCards = ownerCards.where((card) {
            final method = (card['payment_method'] ?? '').toString().toUpperCase().replaceAll(' ', '_');
            return selectedCountry != null &&
                selectedMethod != null &&
                (card['country'] ?? '').toString() == selectedCountry &&
                method == selectedMethod;
          }).toList();
          final chosenCards = matchingCards.where((card) => card['id'].toString() == selectedCardId).toList();
          final selectedCard = chosenCards.isEmpty ? null : chosenCards.first;
          final localRateRow = selectedCountry == null
              ? null
              : exchangeRates[selectedCountry] ??
                  (selectedCountry.toUpperCase() == 'UAE' ? exchangeRates['United Arab Emirates'] : null);
          final localRate = (localRateRow?['usd_rate'] as num?)?.toDouble();
          final localCurrency = (localRateRow?['currency_code'] ?? '').toString();
          final localSymbol = (localRateRow?['currency_symbol'] ?? '').toString();
          String localAmountFor(int usd) => localRate == null
              ? ''
              : localSymbol + ' ' + (usd * localRate).toStringAsFixed(localCurrency == 'AED' ? 2 : 0);
          final baseCoins = selectedAmount == null ? 0 : (selectedAmount! * coinsPerUsd).round();
          final bonusPercent = selectedAmount == null ? 0.0 : _manualTopupBonusPercent(selectedAmount!.toDouble());
          final bonusCoins = (baseCoins * bonusPercent / 100).round();
          final totalCoins = baseCoins + bonusCoins;

          Widget copyLine(String label, String value) => ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(label, style: const TextStyle(color: Color(0xFF766A83), fontSize: 10)),
            subtitle: SelectableText(value, style: const TextStyle(color: Color(0xFF3D3451), fontWeight: FontWeight.w800)),
            trailing: IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.copy_rounded, color: Color(0xFF7652A6), size: 18),
              onPressed: value.trim().isEmpty ? null : () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(label + ' copied.')));
              },
            ),
          );

          return Padding(
            padding: EdgeInsets.only(
              left: 14,
              right: 14,
              top: 16,
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 16,
            ),
            child: SizedBox(
              height: MediaQuery.of(sheetContext).size.height * .88,
              child: ListView(
                children: [
                  const Center(child: Text('ZOONL LIVE • OFFICIAL TOP-UP',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16))),
                  const SizedBox(height: 5),
                  const Center(child: Text('Select package, country and payment method.',
                    style: TextStyle(color: Colors.white70, fontSize: 11))),
                  const SizedBox(height: 12),
                  Card(
                    color: Colors.white.withOpacity(.97),
                    child: ListTile(
                      leading: const Icon(Icons.verified_user_rounded, color: Color(0xFF7C69D8), size: 29),
                      title: const Text('OFFICIAL TOP-UP AGENCIES',
                        style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w900)),
                      subtitle: const Text('Browse verified ZOONL LIVE agencies.',
                        style: TextStyle(color: ZoonlTheme.textSecondary, fontSize: 10)),
                      trailing: const Icon(Icons.chevron_right, color: Color(0xFF7C69D8)),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => const OfficialAgencyDirectoryScreen(agencyType: 'topup'),
                        ));
                      },
                    ),
                  ),
                  Card(
                    color: Colors.white.withOpacity(.97),
                    child: ListTile(
                      leading: const Icon(Icons.receipt_long_rounded, color: Color(0xFF3D8D9A), size: 27),
                      title: const Text('TOP-UP HISTORY & RECEIPTS',
                        style: TextStyle(color: ZoonlTheme.textPrimary, fontWeight: FontWeight.w900)),
                      subtitle: const Text('View submitted payments and verification status.',
                        style: TextStyle(color: ZoonlTheme.textSecondary, fontSize: 10)),
                      trailing: const Icon(Icons.chevron_right, color: Color(0xFF3D8D9A)),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => const UserTopupHistoryScreen(),
                        ));
                      },
                    ),
                  ),
                  ZoonlTopupOfferBanner(onTap: () => Navigator.of(sheetContext).pop()),
                  if (countries.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Official payment cards are not configured yet. Please check again later.'),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFF30264F), Color(0xFF3B587B), Color(0xFF286F77)]),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFB9D9EF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('CHOOSE COIN PACKAGE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                        const SizedBox(height: 10),
                        GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.25,
                          children: packages.map((amount) {
                            final active = selectedAmount == amount;
                            final coins = (amount * coinsPerUsd).round();
                            return InkWell(
                              borderRadius: BorderRadius.circular(13),
                              onTap: submitted ? null : () => setSheetState(() => selectedAmount = amount),
                              child: Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(colors: active
                                    ? const [Color(0xFFFFE8AA), Color(0xFFFFB95F)]
                                    : const [Color(0xFFF8F5FF), Color(0xFFDCEBFF)]),
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(color: active ? const Color(0xFFFFF2C9) : const Color(0xFFB9C6E2), width: active ? 2 : 1),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text('\
                                    Text(coins.toString(), maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: active ? const Color(0xFF684516) : const Color(0xFF4D5275),
                                        fontWeight: FontWeight.w800, fontSize: 10)),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        if (selectedAmount != null) ...[
                          const Divider(color: Color(0x66FFFFFF)),
                          Text('TOTAL: ' + totalCoins.toString() + ' COINS',
                            style: const TextStyle(color: Color(0xFFFFE8A9), fontWeight: FontWeight.w900, fontSize: 13)),
                          Text('USD ' + selectedAmount.toString() + ' • Base ' + baseCoins.toString() +
                            ' + Bonus ' + bonusCoins.toString() + ' (' + bonusPercent.toStringAsFixed(0) + '%)',
                            style: const TextStyle(color: Colors.white70, fontSize: 10)),
                          if (localRate != null)
                            Text('Estimated local payment: ' + localAmountFor(selectedAmount!),
                              style: const TextStyle(color: Color(0xFFFFE8A9), fontSize: 12, fontWeight: FontWeight.w900)),
                          Text('Official rate: 1 USD = ' + coinsPerUsd.toStringAsFixed(0) + ' Coins',
                            style: const TextStyle(color: Colors.white70, fontSize: 10)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('PAYMENT COUNTRY', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: selectedCountry,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      filled: true, fillColor: Color(0xFFF7F3FF),
                      hintText: 'Select country',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(13))),
                    ),
                    items: countries.map((country) => DropdownMenuItem(value: country, child: Text(country))).toList(),
                    onChanged: submitted ? null : (value) => setSheetState(() {
                      selectedCountry = value;
                      selectedCardId = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  const Text('PAYMENT METHOD', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, children: [
                    ChoiceChip(
                      label: const Text('Bank Transfer'),
                      selected: selectedMethod == 'BANK_TRANSFER',
                      onSelected: submitted ? null : (value) => setSheetState(() {
                        selectedMethod = value ? 'BANK_TRANSFER' : null;
                        selectedCardId = null;
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('Wallet'),
                      selected: selectedMethod == 'WALLET',
                      onSelected: submitted ? null : (value) => setSheetState(() {
                        selectedMethod = value ? 'WALLET' : null;
                        selectedCardId = null;
                      }),
                    ),
                  ]),
                  if (selectedCountry != null && selectedMethod != null) ...[
                    const SizedBox(height: 12),
                    const Text('AVAILABLE PAYMENT CARDS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                    if (matchingCards.isEmpty)
                      const Card(child: Padding(
                        padding: EdgeInsets.all(14),
                        child: Text('No active payment card is available for this country and method yet.'),
                      )),
                    for (final card in matchingCards)
                      Card(
                        color: selectedCardId == card['id'].toString() ? const Color(0xFFE8F4FF) : const Color(0xFFF8F5FF),
                        child: ListTile(
                          leading: selectedMethod == 'WALLET' && _walletLogoFor((card['wallet_name'] ?? '').toString()).isNotEmpty
                            ? Image.network(_walletLogoFor((card['wallet_name'] ?? '').toString()), width: 42, height: 42, fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(Icons.account_balance_wallet, color: Color(0xFF72519D)))
                            : Icon(selectedMethod == 'WALLET' ? Icons.account_balance_wallet : Icons.account_balance,
                                color: const Color(0xFF72519D), size: 30),
                          title: Text((selectedMethod == 'WALLET' ? card['wallet_name'] : card['bank_name']).toString(),
                            style: const TextStyle(color: Color(0xFF46365D), fontWeight: FontWeight.w900)),
                          subtitle: Text((card['label'] ?? '').toString(), style: const TextStyle(color: Color(0xFF756A83), fontSize: 10)),
                          trailing: selectedCardId == card['id'].toString()
                            ? const Icon(Icons.check_circle, color: Color(0xFF208C75))
                            : const Icon(Icons.chevron_right, color: Color(0xFF8063A6)),
                          onTap: submitted ? null : () => setSheetState(() => selectedCardId = card['id'].toString()),
                        ),
                      ),
                  ],
                  if (selectedCard != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: selectedMethod == 'WALLET'
                          ? const LinearGradient(colors: [Color(0xFFF4FFF1), Color(0xFFE2F4E7)])
                          : const LinearGradient(colors: [Color(0xFFF1F5FF), Color(0xFFE1E9FA)]),
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(color: const Color(0xFFD4D9E9)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            if (selectedMethod == 'WALLET' && _walletLogoFor((selectedCard['wallet_name'] ?? '').toString()).isNotEmpty)
                              Image.network(_walletLogoFor((selectedCard['wallet_name'] ?? '').toString()), width: 58, height: 38, fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(Icons.account_balance_wallet, color: Color(0xFF5B9A68), size: 30))
                            else
                              Icon(selectedMethod == 'WALLET' ? Icons.account_balance_wallet : Icons.account_balance,
                                color: const Color(0xFF68518E), size: 32),
                            const SizedBox(width: 8),
                            const Expanded(child: Text('ZOONL LIVE PAYMENT DETAILS',
                              style: TextStyle(color: Color(0xFF3F3557), fontWeight: FontWeight.w900, fontSize: 12))),
                          ]),
                          const Divider(color: Color(0x33806C9B)),
                          if (selectedAmount != null)
                            copyLine('Amount to send', 'USD ' + selectedAmount.toString() +
                              (localRate == null ? '' : ' • ' + localAmountFor(selectedAmount!))),
                          copyLine('Account Holder', (selectedCard['account_name'] ?? '').toString()),
                          if (selectedMethod == 'BANK_TRANSFER') ...[
                            copyLine('Bank Name', (selectedCard['bank_name'] ?? '').toString()),
                            copyLine('IBAN', (selectedCard['iban'] ?? '').toString()),
                            copyLine('Account Number', (selectedCard['account_number'] ?? '').toString()),
                          ] else ...[
                            copyLine('Wallet Name', (selectedCard['wallet_name'] ?? '').toString()),
                            copyLine('Mobile / Wallet Number', (selectedCard['wallet_number'] ?? '').toString()),
                          ],
                          if ((selectedCard['instructions'] ?? '').toString().trim().isNotEmpty)
                            Text((selectedCard['instructions'] ?? '').toString(),
                              style: const TextStyle(color: Color(0xFF645B73), fontSize: 10)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: submitted || submitting ? null : () async {
                        final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
                        if (picked != null) setSheetState(() => receipt = picked);
                      },
                      icon: const Icon(Icons.upload_file_rounded),
                      label: Text(receipt == null ? 'SELECT PAYMENT SCREENSHOT' : 'CHANGE PAYMENT SCREENSHOT'),
                    ),
                    if (receipt != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: const Color(0xFFF7F3FF), borderRadius: BorderRadius.circular(14)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.file(File(receipt!.path), height: 150, width: double.infinity, fit: BoxFit.contain),
                          ),
                          Text(receipt!.name, style: const TextStyle(color: Color(0xFF5B4B70), fontSize: 10)),
                        ]),
                      ),
                    ],
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: submitting || submitted || selectedAmount == null || receipt == null ? null : () async {
                        setSheetState(() { submitting = true; statusMessage = null; });
                        try {
                          final ext = receipt!.name.contains('.') ? receipt!.name.split('.').last.toLowerCase() : 'jpg';
                          final receiptPath = uid + '/' + DateTime.now().millisecondsSinceEpoch.toString() + '.' + ext;
                          await db.storage.from('topup-receipts-private').upload(
                            receiptPath,
                            File(receipt!.path),
                            fileOptions: FileOptions(contentType: receipt!.mimeType ?? 'image/jpeg', upsert: false),
                          );
                          final reference = 'UPLOAD-' + DateTime.now().millisecondsSinceEpoch.toString();
                          final result = await db.rpc('submit_manual_topup_request', params: {
                            'p_payment_channel_id': selectedCard['id'],
                            'p_amount_usd': selectedAmount,
                            'p_payment_reference': reference,
                            'p_receipt_path': receiptPath,
                          });
                          final data = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
                          setSheetState(() {
                            submitted = true;
                            submitting = false;
                            statusMessage = 'WAITING FOR VERIFICATION • ' +
                              (data['coins'] ?? totalCoins).toString() + ' Coins will be credited after approval.';
                          });
                          await _load();
                        } catch (error) {
                          setSheetState(() { submitting = false; statusMessage = 'Upload failed: ' + error.toString(); });
                        }
                      },
                      icon: submitting
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.verified_user_rounded),
                      label: Text(submitting ? 'SUBMITTING...' : 'CONFIRM PAYMENT UPLOAD'),
                    ),
                  ],
                  if (statusMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: submitted ? const Color(0xFFE0F5EA) : const Color(0xFFFFF1E3),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: submitted ? const Color(0xFF6BBE93) : const Color(0xFFE6B27D)),
                      ),
                      child: Text(statusMessage!, style: TextStyle(
                        color: submitted ? const Color(0xFF276B4C) : const Color(0xFF85512A),
                        fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ],
                  if (topupBadge.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Card(
                      color: const Color(0xFF6D4BA1),
                      child: ListTile(
                        leading: const Icon(Icons.verified_user_rounded, color: Colors.white),
                        title: const Text('OFFICIAL TOP-UP AGENT', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                        subtitle: Text('Agent ID #' + (topupBadge['official_topup_id'] ?? '').toString(), style: const TextStyle(color: Colors.white70)),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => const OfficialTopupAgentPortalScreen(),
                          ));
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatCompactBalance(String rawValue) {
    final amount = num.tryParse(rawValue.replaceAll(',', '').trim()) ?? 0;
    if (amount < 1000000) return amount.toStringAsFixed(0);
    final millions = amount / 1000000;
    return (millions == millions.roundToDouble()
        ? millions.toStringAsFixed(0)
        : millions.toStringAsFixed(1)) + 'M';
  }

  Widget _profileBalanceTile({
    required String title,
    required String subtitle,
    required String value,
    required String imageUrl,
    required VoidCallback onTap,
    required List<Color> gradient,
    required Color textColor,
    required Color subtitleColor,
    required Color borderColor,
    required ZoonlCurrencyKind fallbackKind,
  }) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            height: 108,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradient,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor, width: 1.3),
              boxShadow: const [
                BoxShadow(color: Color(0x2A1C1830), blurRadius: 10, offset: Offset(0, 4)),
              ],
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 39,
                  height: 39,
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => ZoonlCurrencyIcon(kind: fallbackKind, size: 34),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: textColor, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: .25)),
                      const SizedBox(height: 2),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: subtitleColor, fontSize: 9, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(_formatCompactBalance(value), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: textColor, fontSize: 18, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _profileMoneyCard({
    required String title,
    required String subtitle,
    required String value,
    required String imageUrl,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFF9F5FF),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFD8C6EB), width: 1.2),
            boxShadow: const [
              BoxShadow(color: Color(0x227D68B0), blurRadius: 12, offset: Offset(0, 4)),
            ],
          ),
          child: Row(
            children: [
              SizedBox(
                width: 58,
                height: 58,
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 40),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(
                      color: Color(0xFF57347E), fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: .7)),
                    const SizedBox(height: 3),
                    Text(subtitle, style: const TextStyle(color: Color(0xFF766A83), fontSize: 11)),
                    const SizedBox(height: 4),
                    Text(value, style: const TextStyle(
                      color: Color(0xFF49395F), fontSize: 21, fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Color(0xFF8B5CF6)),
            ],
          ),
        ),
      ),
    );
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  static const List<int> _dailyStarThresholds = <int>[
    10000, 50000, 200000, 1000000, 2000000,
  ];

  String _dailyStarTierTitle(int star) => switch (star) {
    3 => 'Rising Star',
    4 => 'Big Star',
    5 => 'Super Star',
    _ => '$star Star',
  };

  // Use the exact Star artwork uploaded to the existing public bucket.
  String _dailyStarBadgeFile(int star) => switch (star.clamp(0, 5).toInt()) {
    0 => '1796937204433.png',
    1 => '1796936987508.png',
    2 => '1796936991702.png',
    3 => '1796936999923.png',
    4 => '1796937232074.png',
    _ => '1796937003763.png',
  };

  String _dailyStarPattiFile(int star) => switch (star.clamp(1, 5).toInt()) {
    1 => '1796936898729.png',
    2 => '1796936974459.png',
    3 => '1796936979709.png',
    4 => '1796936982770.png',
    _ => '1796936970545.png',
  };

  String _dailyStarAssetUrl(String fileName) =>
      db.storage.from('zoonl-live-cosmetics').getPublicUrl('Room star/$fileName');

  Widget _dailyStarProfileCard() {
    final star = ((dailyStar['current_star'] as num?)?.toInt() ?? 0).clamp(0, 5).toInt();
    final coins = (dailyStar['total_coins'] as num?)?.toInt() ?? 0;
    final target = star >= 5 ? _dailyStarThresholds.last : _dailyStarThresholds[star];
    final previous = star == 0 ? 0 : _dailyStarThresholds[star - 1];
    final progress = star >= 5
        ? 1.0
        : ((coins - previous) / (target - previous)).clamp(0.0, 1.0).toDouble();
    final remaining = (target - coins).clamp(0, target);
    return GestureDetector(
      onTap: _showDailyStarProfileHistory,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF35233E), Color(0xFF1C2039), Color(0xFF30203B)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFFFD66E).withOpacity(.65)),
          boxShadow: const [
            BoxShadow(color: Color(0x33201032), blurRadius: 12, offset: Offset(0, 5)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('DAILY STAR • AUTO PROGRESS',
                    style: TextStyle(color: Color(0xFFFFD66E), fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: .6)),
                ),
                const Icon(Icons.history_rounded, color: Colors.white70, size: 18),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 112,
                  height: 42,
                  child: ColorFiltered(
                    colorFilter: star == 0
                        ? const ColorFilter.matrix(<double>[
                            .2126,.7152,.0722,0,0,
                            .2126,.7152,.0722,0,0,
                            .2126,.7152,.0722,0,0,
                            0,0,0,1,0,
                          ])
                        : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                    child: Image.network(
                      _dailyStarAssetUrl(_dailyStarPattiFile(star == 0 ? 1 : star)),
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(star >= 3 ? '$star STAR • ${_dailyStarTierTitle(star).toUpperCase()}' : '$star STAR',
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 3),
                      Text(
                        star == 5 ? '2,000,000 coins reached' : '${remaining.toString()} coins to ${star + 1} Star',
                        style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text('${coins.toString()} / ${target.toString()} daily coins',
                        style: const TextStyle(color: Color(0xFFFFD66E), fontSize: 10, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),

              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: Colors.white24,
                valueColor: const AlwaysStoppedAnimation(Color(0xFFFFD66E)),
              ),
            ),
            const SizedBox(height: 7),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(star == 5 ? 'MAXIMUM STAR REACHED' : '${(progress * 100).round()}% COMPLETE',
                  style: const TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w800)),
                if (star == 5)
                  const Text('GENIE ENTRANCE UNLOCKED',
                    style: TextStyle(color: Color(0xFFD7A8FF), fontSize: 9, fontWeight: FontWeight.w900)),
                if (star < 5)
                  const Text('VIEW GIFT HISTORY  ›',
                    style: TextStyle(color: Color(0xFFFFD66E), fontSize: 9, fontWeight: FontWeight.w900)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDailyStarProfileHistory() async {
    final todayCoins = (dailyStar['total_coins'] as num?)?.toInt() ?? 0;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF171321),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .82,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('DAILY STAR • COMPLETE GIFT HISTORY',
                  style: TextStyle(color: Color(0xFFFFD66E), fontWeight: FontWeight.w900, fontSize: 14)),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    const Text('PATTI PROGRESS • TODAY (UTC)',
                      style: TextStyle(color: Color(0xFFFFD66E), fontWeight: FontWeight.w900, fontSize: 11)),
                    const SizedBox(height: 7),
                    for (var index = 0; index < _dailyStarThresholds.length; index++)
                      Builder(builder: (context) {
                        final milestone = _dailyStarThresholds[index];
                        final completed = todayCoins >= milestone;
                        final left = (milestone - todayCoins).clamp(0, milestone);
                        final tier = index + 1;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFF292137),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: completed ? const Color(0xFFFFD66E) : Colors.white12),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 82, height: 28,
                                child: ColorFiltered(
                                  colorFilter: completed
                                      ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
                                      : const ColorFilter.matrix(<double>[
                                          .2126,.7152,.0722,0,0,
                                          .2126,.7152,.0722,0,0,
                                          .2126,.7152,.0722,0,0,
                                          0,0,0,1,0,
                                        ]),
                                  child: Image.network(
                                    _dailyStarAssetUrl(_dailyStarPattiFile(tier)),
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${_dailyStarTierTitle(tier)} • ${milestone.toString()} Coins',
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
                                    Text(completed ? 'Completed today' : '${left.toString()} coins remaining',
                                      style: const TextStyle(color: Colors.white60, fontSize: 10)),
                                  ],
                                ),
                              ),

                            ],
                          ),
                        );
                      }),
                    const SizedBox(height: 12),
                    const Text('GIFT RECORDS • ALL DAYS',
                      style: TextStyle(color: Color(0xFFFFD66E), fontWeight: FontWeight.w900, fontSize: 11)),
                    if (dailyStarRecords.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: Text('No gift history yet.', style: TextStyle(color: Colors.white70))),
                      ),
                    for (final row in dailyStarRecords)
                      Builder(builder: (context) {
                        final time = DateTime.tryParse(row['created_at']?.toString() ?? '')?.toLocal();
                        final bonus = (row['bonus_diamonds'] as num?)?.toInt() ?? 0;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFD66E)),
                          title: Text('${row['gift_name']} • ${row['coins_spent']} Coins',
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                          subtitle: Text(
                            '${row['sender_name']} → ${profile['display_name'] ?? 'Host'} • ${row['day_utc']} • ${time == null ? '' : time.toString().substring(11, 16)} • Total ${row['total_coins_after']} • ${row['star_after']} Star',
                            style: const TextStyle(color: Colors.white60, fontSize: 10)),
                          trailing: Text(bonus > 0 ? '+${bonus} Diamonds' : 'Logged',
                            style: const TextStyle(color: Color(0xFFFFD66E), fontSize: 10, fontWeight: FontWeight.w900)),
                        );
                      }),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileLoading() => const Center(
    child: SizedBox(
      width: 190,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('ZOONL LIVE', style: TextStyle(
            color: Color(0xFFBFA0E8), fontSize: 17,
            fontWeight: FontWeight.w900, letterSpacing: 1.8,
          )),
          SizedBox(height: 12),
          LinearProgressIndicator(minHeight: 2, color: Color(0xFFBFA0E8)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (loading) return _profileLoading();
    if (error != null) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(error!, style: const TextStyle(color: Colors.white)), ElevatedButton(onPressed: _load, child: const Text('Retry'))]));
    final name = (profile['display_name'] ?? publicProfile['display_name'] ?? publicProfile['username'] ?? 'ZOONL User').toString();
    final avatar = (profile['avatar_url'] ?? publicProfile['avatar_url'] ?? '').toString();
    final profileBackground = (profile['profile_background_url'] ?? '').toString();
    final zoonlId = (publicProfile['zoonl_id'] ?? 'Not assigned').toString();
    final tabs = {'Friends': friends, 'Followers': followers, 'Following': following};
    final people = tabs[selectedList]!;
    return Container(
      color: ZoonlTheme.background,
      child: RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
      const Align(
        alignment: Alignment.centerLeft,
        child: Text('MY PROFILE', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
      ),
      const SizedBox(height: 4),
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
              )
            : null,        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xFFD8C6EB))),
        foregroundDecoration: BoxDecoration(
          image: DecorationImage(
            image: NetworkImage(_defaultProfileOuterFrameUrl),
            fit: BoxFit.fill,
            onError: (_, __) {},
          ),
        ),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const SizedBox(width: 44),
            SizedBox(
              width: 124,
              height: 124,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircleAvatar(radius: 43, backgroundColor: const Color(0xFFBBA6F5),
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
                  if (topupBadge.isNotEmpty)
                    Positioned(right: 2, bottom: 4, child: Container(
                      width: 30, height: 30,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFFFFE1A8), Color(0xFFB88AE8), Color(0xFF8BD9E8)]),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [BoxShadow(color: Color(0x887B55A8), blurRadius: 8)],
                      ),
                      child: const Icon(Icons.verified_rounded, color: Color(0xFF50366F), size: 19),
                    )),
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
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: _profileThemeEnabled
                  ? const [
                      BoxShadow(color: Color(0xAA9A69FF), blurRadius: 22, spreadRadius: 2),
                      BoxShadow(color: Color(0x6673DFFF), blurRadius: 12, spreadRadius: 1),
                    ]
                  : const [],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (_profileThemeEnabled)
                  Positioned.fill(
                    child: Opacity(
                      opacity: .72,
                      child: Image.network(
                        _profileInnerThemeFrameUrl,
                        fit: BoxFit.fill,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                            Text(name, style: TextStyle(
                              color: vvipMembership.isNotEmpty ? const Color(0xFF9BCBFF)
                                  : svipMembership.isNotEmpty ? const Color(0xFFFF3154) : Colors.white,
                              fontSize: 24, fontWeight: FontWeight.bold,
                              shadows: vvipMembership.isNotEmpty
                                  ? const [Shadow(color: Color(0xFF4D8DFF), blurRadius: 14), Shadow(color: Color(0xFFBCEBFF), blurRadius: 5)]
                                  : svipMembership.isNotEmpty
                                      ? const [Shadow(color: Color(0xFFFF3154), blurRadius: 14), Shadow(color: Color(0xFFFFB1BE), blurRadius: 5)]
                                      : const [Shadow(color: Color(0xCC10091D), blurRadius: 6, offset: Offset(0, 2)),
                                          Shadow(color: Color(0x887E4DB8), blurRadius: 10)])),
                            Builder(builder: (context) {
                              final admin = officialRoleBadges['admin'] is Map
                                  ? Map<String, dynamic>.from(officialRoleBadges['admin']) : <String, dynamic>{};
                              final agency = officialRoleBadges['agency'] is Map
                                  ? Map<String, dynamic>.from(officialRoleBadges['agency']) : <String, dynamic>{};
                              final publicId = topupBadge['official_topup_id']?.toString()
                                  ?? admin['public_id']?.toString()
                                  ?? agency['public_id']?.toString();
                              final label = topupBadge.isNotEmpty
                                  ? 'ZOONL LIVE • OFFICIAL TOP-UP AGENT'
                                  : admin.isNotEmpty ? (admin['label'] ?? 'ZOONL LIVE • OFFICIAL ADMIN').toString()
                                  : agency.isNotEmpty ? 'ZOONL LIVE • ${agency['agency_name'] ?? 'OFFICIAL AGENCY'}'
                                  : '';
                              return Column(children: [
                                Text(publicId != null
                                    ? 'ID: $publicId  •  ${profile['country'] ?? 'Country not set'}'
                                    : 'ZOONL ID: $zoonlId  •  ${profile['country'] ?? 'Country not set'}',
                                  style: const TextStyle(color: Color(0xFFF4EFFA), fontWeight: FontWeight.w700)),
                                if (label.isNotEmpty) ZoonlOfficialRoleBadge(label: label, publicId: publicId),
                              ]);
                            }),
                            Builder(builder: (context) {
                              final seen = DateTime.tryParse(publicProfile['last_seen_at']?.toString() ?? '');
                              final joined = DateTime.tryParse(profile['created_at']?.toString() ?? '');
                              final online = seen != null && DateTime.now().toUtc().difference(seen.toUtc()).inMinutes < 2;
                              final liveNow = publicProfile['is_live'] == true;
                              String ago(DateTime? value) {
                                if (value == null) return 'Not available';
                                final diff = DateTime.now().toUtc().difference(value.toUtc());
                                if (diff.inDays > 0) return diff.inDays.toString() + 'd ago';
                                if (diff.inHours > 0) return diff.inHours.toString() + 'h ago';
                                if (diff.inMinutes > 0) return diff.inMinutes.toString() + 'm ago';
                                return 'just now';
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Text(
                                  (liveNow ? '● LIVE NOW' : (online ? '● ONLINE' : '● OFFLINE • ' + ago(seen))) +
                                      '  •  Joined ' + ago(joined),
                                  style: TextStyle(color: liveNow ? Colors.redAccent : (online ? Colors.greenAccent : Colors.white70), fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                              );
                            }),
                            if ((profile['bio'] ?? publicProfile['bio'] ?? '').toString().isNotEmpty)
                              Padding(padding: const EdgeInsets.only(top: 10), child: Text((profile['bio'] ?? publicProfile['bio']).toString(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))),
                  
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _stat('Friends', friends.length, () => _showConnections('Friends', friends)), _stat('Followers', followers.length, () => _showConnections('Followers', followers)), _stat('Following', following.length, () => _showConnections('Following', following)),
          ]),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const UserLevelDesignScreen(),
                  ));
                },
                child: _levelSticker(
                label: 'USER LEVEL',
                level: profile['user_level'] ?? 1,
                colors: const [Color(0xFF8A72B5), Color(0xFFB9A4D2), Color(0xFFE8DDF3)],
                rim: const Color(0xFFB9A4D2),
                marker: Icons.workspace_premium_rounded,
                compact: true,
                ),
              ),
              if (profile['is_verified'] == true)
                Tooltip(
                  message: 'Host ID verification approved',
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E9B72).withOpacity(.16),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF66D7AE), width: 1.2),
                    ),
                    child: const Icon(Icons.verified_rounded, color: Color(0xFF66D7AE), size: 22),
                  ),
                ),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const ReceiverRoundLevelScreen(),
                  ));
                },
                child: _levelSticker(
                label: (talentTierData['name'] ?? 'TALENT / CROWN').toString(),
                level: profile['talent_level'] ?? 1,
                colors: [
                  _levelHexColor(talentTierData['gradient_from'], const Color(0xFFFB7185)),
                  _levelHexColor(talentTierData['gradient_to'], const Color(0xFFE11D48)),
                ],
                rim: _levelHexColor(talentTierData['rim_color'], const Color(0xFFFDE047)),
                marker: _talentShapeIcon(talentTierData['shape']?.toString() ?? 'heart'),
                ),
              ),
              if ((profile['vip_tier'] ?? '').toString().isNotEmpty)
                _levelPill('VIP', profile['vip_tier'], const Color(0xFFF08AC8)),
              if (vvipMembership.isNotEmpty)
                Tooltip(message: 'VVIP membership active', child: Image.network(
                  'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796897553566.png',
                  width: 42, height: 42, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Text('VVIP', style: TextStyle(color: Color(0xFFFF806F), fontWeight: FontWeight.w900, fontSize: 10)),
                ))
              else if (svipMembership.isNotEmpty)
                Tooltip(message: 'SVIP membership active', child: Image.network(
                  'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796898010630.png',
                  width: 40, height: 40, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Text('SVIP', style: TextStyle(color: Color(0xFFC9A0FF), fontWeight: FontWeight.w900, fontSize: 10)),
                )),
            ],
          ),
          if ((talentLevelData['tier'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Talent tier: ${talentLevelData['tier']}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ),
        ]),
      ),
      Container(
        margin: const EdgeInsets.only(top: 10, bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFF2E8FF), Color(0xFFE7F7FF)]),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFD8C6EB), width: 1.2),
        ),
        child: Row(children: [
          Image.network(_profileInnerThemeFrameUrl, width: 54, height: 54, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(Icons.auto_awesome, color: Color(0xFF8B5CF6), size: 34)),
          const SizedBox(width: 10),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('PROFILE THEMES', style: TextStyle(color: Color(0xFF573B78), fontWeight: FontWeight.w900, fontSize: 12)),
            SizedBox(height: 3),
            Text('Purple Crystal Inner Frame', style: TextStyle(color: Color(0xFF65547B), fontSize: 11)),
            Text('Permanent outer frame stays in place.', style: TextStyle(color: Color(0xFF806F95), fontSize: 9)),
          ])),
          Switch.adaptive(value: _profileThemeEnabled, onChanged: (_) => _toggleProfileTheme(),
            activeColor: const Color(0xFF8B5CF6)),
        ]),
      ),
      if (isOwner) ...[
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF55377C), Color(0xFF7C59A5), Color(0xFF329F9B)]),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFFFE4B1), width: 1.3),
            boxShadow: const [BoxShadow(color: Color(0x33704C9B), blurRadius: 14, offset: Offset(0, 5))],
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            leading: const CircleAvatar(
              backgroundColor: Color(0xFFFFE7B6),
              child: Icon(Icons.admin_panel_settings_rounded, color: Color(0xFF55377C)),
            ),
            title: const Text('OWNER MANAGEMENT CENTER',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
            subtitle: const Text('Platform controls • Agencies • Users • Top-ups • Security',
              style: TextStyle(color: Colors.white70, fontSize: 10)),
            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const RolePortalGateScreen(),
            )),
          ),
        ),
      ],
      Row(
        children: [
          _profileBalanceTile(
            title: 'TOP UP',
            subtitle: 'Beans Balance',
            value: (wallet['coins'] ?? profile['coins'] ?? 0).toString(),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796822784488.png',
            onTap: _openTopUpOptions,
            gradient: const [Color(0xFFFFE7A2), Color(0xFFFFC05C), Color(0xFFFF9855)],
            textColor: const Color(0xFF5D3513),
            subtitleColor: const Color(0xFF80501E),
            borderColor: const Color(0xFFFFD98B),
            fallbackKind: ZoonlCurrencyKind.coins,
          ),
          const SizedBox(width: 9),
          _profileBalanceTile(
            title: 'DIAMOND BALANCE',
            subtitle: 'Your earned Diamonds',
            value: (wallet['diamonds'] ?? 0).toString(),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796822950882.png',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const EarningsScreen(),
            )),
            gradient: const [Color(0xFFFFC2CA), Color(0xFFE96D82), Color(0xFFB83B5A)],
            textColor: Colors.white,
            subtitleColor: const Color(0xFFFFE9ED),
            borderColor: const Color(0xFFFFD5DD),
            fallbackKind: ZoonlCurrencyKind.diamonds,
          ),
        ],
      ),
      const SizedBox(height: 10),
      _section('SVIP / VVIP MEMBERSHIPS'),
      Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF7650A8), Color(0xFFB45B91), Color(0xFF367F9E)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFFFD8EF), width: 1.5),
          boxShadow: const [
            BoxShadow(color: Color(0x33704C9B), blurRadius: 12, offset: Offset(0, 5)),
          ],
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          leading: Container(
            width: 56,
            height: 52,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFE2EF), Color(0xFFE0D1FF), Color(0xFFCFF2FF)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFFD8EF), width: 1.4),
              boxShadow: const [
                BoxShadow(color: Color(0x557B55A8), blurRadius: 9, offset: Offset(0, 3)),
              ],
            ),
            child: Image.network(
              'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796897553566.png',
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(Icons.workspace_premium_rounded, color: Color(0xFF9B5AC5), size: 32),
            ),
          ),
          title: const Text('SVIP & VVIP Store',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          subtitle: Text('SVIP: ${svipMembership.isEmpty ? 'Not active' : 'Active'} • VVIP: ${vvipMembership.isEmpty ? 'Not active' : 'Active'}',
            style: const TextStyle(color: Color(0xE0FFFFFF), fontSize: 10)),
          trailing: const Icon(Icons.chevron_right, color: Color(0xFFFFE1A2)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const SvipStoreScreen(),
          )).then((_) => _load()),
        ),
      ),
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
            () => _openCosmeticCatalog(bagOnly: false),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_store.jpeg.png'),
          _profileFolder(Icons.inventory_2_rounded, 'My Bag', const Color(0xFF35AFA8),
            () => _openCosmeticCatalog(bagOnly: true),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_my_bag.jpeg.png'),
          if (topupBadge.isNotEmpty)
             _profileFolder(Icons.business_rounded, 'Agency Portal', const Color(0xFFB98BE8),
               () => Navigator.of(context).push(MaterialPageRoute<void>(
                 builder: (_) => const OfficialAgencyPortalScreen(),
               ))),
           if (topupBadge.isNotEmpty)
             _profileFolder(Icons.verified_user_rounded, 'Top-up Agent Portal', const Color(0xFF55AFA8),
               () => Navigator.of(context).push(MaterialPageRoute<void>(
                 builder: (_) => const OfficialTopupAgentPortalScreen(),
               ))),
           _profileFolder(Icons.verified_rounded, 'Official Host Agencies', const Color(0xFF7C69D8),
             () => Navigator.of(context).push(MaterialPageRoute<void>(
               builder: (_) => const OfficialAgencyDirectoryScreen(agencyType: 'host'),
             ))),
           _profileFolder(Icons.live_tv_rounded, 'Host Portal', const Color(0xFF6F9ED5),
             () => Navigator.of(context).push(MaterialPageRoute<void>(
               builder: (_) => const OfficialHostPortalScreen(),
             ))),
           _profileFolder(Icons.workspace_premium_rounded, 'My Level', const Color(0xFFE4A94E),
            () => Navigator.of(context).push<void>(MaterialPageRoute<void>(
              builder: (_) => const UserLevelDesignScreen(),
            )),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_my_level.jpeg.png'),
          _profileFolder(Icons.auto_awesome_rounded, 'Frames', const Color(0xFFCE79D8),
            () => _openCosmeticCatalog(bagOnly: false, category: 'AVATAR_FRAME'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_frames.jpeg.png'),
          _profileFolder(Icons.wallpaper_rounded, 'Backgrounds', const Color(0xFF5D9ED8),
            () => _openCosmeticCatalog(bagOnly: false, category: 'PROFILE_BG'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_backgrounds.jpeg.png'),
          _profileFolder(Icons.directions_run_rounded, 'Entry Effects', const Color(0xFFE58D59),
            () => _openCosmeticCatalog(bagOnly: false, category: 'ENTRY_EFFECT'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_entry_effects.jpeg.png'),
          _profileFolder(Icons.verified_rounded, 'ID Badges', const Color(0xFF4CAFA1),
            () => _openCosmeticCatalog(bagOnly: false, category: 'ID_BADGE'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_id_badges.jpeg.png'),
          _profileFolder(Icons.chat_bubble_rounded, 'Chat Bubbles', const Color(0xFF7F8EDB),
            () => _openCosmeticCatalog(bagOnly: false, category: 'CHAT_BUBBLE'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_chat_bubbles.jpeg.png'),
          _profileFolder(Icons.folder_rounded, 'Earning', const Color(0xFF42AFA7),
            () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const EarningsScreen(),
            )),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796823181835.png'),
        ],
      ),


    ])));
  }

  Widget _profileFolder(
    IconData icon,
    String label,
    Color color,
    VoidCallback onTap, {
    String? imageUrl,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(17),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.92),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: color.withOpacity(.52), width: 1.1),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(.18),
              blurRadius: 14,
              spreadRadius: .4,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
            width: 48,
            height: 48,
            child: imageUrl != null
                ? Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    cacheWidth: 192,
                    errorBuilder: (_, __, ___) => Icon(icon, color: color, size: 28),
                  )
                : Icon(icon, color: color, size: 25),
          ),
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

  List<Color> _levelGradientColors(dynamic value, List<Color> fallback) {
    final matches = RegExp(r'#[0-9A-Fa-f]{6}').allMatches(value?.toString() ?? '');
    final parsed = matches.map((match) {
      final hex = match.group(0)!.substring(1);
      return Color(int.parse(hex, radix: 16) | 0xFF000000);
    }).toList();
    if (parsed.isEmpty) return fallback;
    if (parsed.length == 1) return [parsed.first, parsed.first];
    return parsed.length > 3 ? parsed.take(3).toList() : parsed;
  }

  Widget _levelSticker({
    required String label,
    required dynamic level,
    required List<Color> colors,
    required Color rim,
    required IconData marker,
    bool compact = false,
  }) {
    if (label.toUpperCase() == 'USER LEVEL') {
      final levelNumber = (int.tryParse(level.toString()) ?? 1).clamp(1, 100);
      final row = userLevelRows.firstWhere(
        (item) => (item['level'] as num?)?.toInt() == levelNumber,
        orElse: () => <String, dynamic>{},
      );
      return ZoonlUserLevelSticker(level: levelNumber, row: row, compact: compact);
    }
    final base = colors.isNotEmpty ? colors.first : const Color(0xFF8B78B8);
    final middle = colors.length > 1 ? colors[1] : base;
    final accent = colors.length > 2 ? colors.last : middle;
    final width = compact ? 68.0 : 76.0;    final height = compact ? 23.0 : 26.0;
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

  String _userLevelBadgeUrl(int level) => '';

  IconData _talentShapeIcon(String shape) {
    switch (shape.trim().toLowerCase()) {
      case 'heart':
      case 'love':
        return Icons.favorite_rounded;
      case 'star':
        return Icons.star_rounded;
      case 'crown':
      case 'royal':
        return Icons.workspace_premium_rounded;
      case 'shield':
        return Icons.shield_rounded;
      case 'diamond':
        return Icons.diamond_rounded;
      case 'flame':
      case 'fire':
        return Icons.local_fire_department_rounded;
      case 'flower':
      case 'blossom':
        return Icons.local_florist_rounded;
      case 'bolt':
      case 'lightning':
        return Icons.bolt_rounded;
      case 'moon':
        return Icons.nightlight_round;
      case 'sun':
        return Icons.wb_sunny_rounded;
      case 'butterfly':
        return Icons.flutter_dash_rounded;
      default:
        return Icons.favorite_rounded;
    }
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

  Widget _levelPill(String label, dynamic level, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(color: color.withOpacity(.16), borderRadius: BorderRadius.circular(18), border: Border.all(color: color.withOpacity(.8))),
    child: Text('$label  ${level.toString()}', style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12)),
  );

  Widget _stat(String label, int value, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Column(children: [
      Text('$value', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
      Text(label, style: const TextStyle(color: Colors.white70)),
    ]),
  );

  void _showConnections(String title, List<Map<String, dynamic>> people) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF172234),
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .58,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            Expanded(
              child: people.isEmpty
                  ? const Center(child: Text('No users in this list yet.', style: TextStyle(color: Colors.white70)))
                  : ListView.builder(
                      itemCount: people.length,
                      itemBuilder: (_, index) {
                        final person = people[index];
                        final avatar = (person['avatar_url'] ?? '').toString();
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                            child: avatar.startsWith('http') ? null : const Icon(Icons.person),
                          ),
                          title: Text((person['display_name'] ?? person['username'] ?? 'ZOONL User').toString(), style: const TextStyle(color: Colors.white)),
                          subtitle: Text('ID: ' + (person['zoonl_id'] ?? '').toString(), style: const TextStyle(color: Colors.white60)),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => PublicUserProfileScreen(initialUser: person),
                            ));
                          },
                        );
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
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
        final ownedRows = await db.from('zoonl_live_user_baggage')
            .select('zoonl_item_code,item_type,is_equipped,expires_at')
            .eq('user_id', userId)
            .eq('project_name', 'ZOONL LIVE')
            .order('created_at', ascending: false);
        final nowUtc = DateTime.now().toUtc();
        final owned = ownedRows.where((row) {
          final expiry = DateTime.tryParse(row['expires_at']?.toString() ?? '');
          return expiry == null || expiry.isAfter(nowUtc);
        }).toList();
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
            prefixIcon: ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 24),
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

  Future<void> _itemAction(Map<String, dynamic> item) async {    if (busy) return;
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
                                      icon: const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 24),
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
} + amount.toString(), style: TextStyle(
                                      color: active ? const Color(0xFF593A12) : const Color(0xFF42365D),
                                      fontWeight: FontWeight.w900, fontSize: 17)),
                                    if (localRate != null)
                                      Text(localAmountFor(amount), maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: active ? const Color(0xFF684516) : const Color(0xFF4D5275),
                                          fontWeight: FontWeight.w900, fontSize: 10)),
                                    const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 20),
                                    Text(coins.toString(), maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: active ? const Color(0xFF684516) : const Color(0xFF4D5275),
                                        fontWeight: FontWeight.w800, fontSize: 10)),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        if (selectedAmount != null) ...[
                          const Divider(color: Color(0x66FFFFFF)),
                          Text('TOTAL: ' + totalCoins.toString() + ' COINS',
                            style: const TextStyle(color: Color(0xFFFFE8A9), fontWeight: FontWeight.w900, fontSize: 13)),
                          Text('USD ' + selectedAmount.toString() + ' • Base ' + baseCoins.toString() +
                            ' + Bonus ' + bonusCoins.toString() + ' (' + bonusPercent.toStringAsFixed(0) + '%)',
                            style: const TextStyle(color: Colors.white70, fontSize: 10)),
                          Text('Official rate: 1 USD = ' + coinsPerUsd.toStringAsFixed(0) + ' Coins',
                            style: const TextStyle(color: Colors.white70, fontSize: 10)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('PAYMENT COUNTRY', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: selectedCountry,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      filled: true, fillColor: Color(0xFFF7F3FF),
                      hintText: 'Select country',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(13))),
                    ),
                    items: countries.map((country) => DropdownMenuItem(value: country, child: Text(country))).toList(),
                    onChanged: submitted ? null : (value) => setSheetState(() {
                      selectedCountry = value;
                      selectedCardId = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  const Text('PAYMENT METHOD', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, children: [
                    ChoiceChip(
                      label: const Text('Bank Transfer'),
                      selected: selectedMethod == 'BANK_TRANSFER',
                      onSelected: submitted ? null : (value) => setSheetState(() {
                        selectedMethod = value ? 'BANK_TRANSFER' : null;
                        selectedCardId = null;
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('Wallet'),
                      selected: selectedMethod == 'WALLET',
                      onSelected: submitted ? null : (value) => setSheetState(() {
                        selectedMethod = value ? 'WALLET' : null;
                        selectedCardId = null;
                      }),
                    ),
                  ]),
                  if (selectedCountry != null && selectedMethod != null) ...[
                    const SizedBox(height: 12),
                    const Text('AVAILABLE PAYMENT CARDS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                    if (matchingCards.isEmpty)
                      const Card(child: Padding(
                        padding: EdgeInsets.all(14),
                        child: Text('No active payment card is available for this country and method yet.'),
                      )),
                    for (final card in matchingCards)
                      Card(
                        color: selectedCardId == card['id'].toString() ? const Color(0xFFE8F4FF) : const Color(0xFFF8F5FF),
                        child: ListTile(
                          leading: selectedMethod == 'WALLET' && _walletLogoFor((card['wallet_name'] ?? '').toString()).isNotEmpty
                            ? Image.network(_walletLogoFor((card['wallet_name'] ?? '').toString()), width: 42, height: 42, fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(Icons.account_balance_wallet, color: Color(0xFF72519D)))
                            : Icon(selectedMethod == 'WALLET' ? Icons.account_balance_wallet : Icons.account_balance,
                                color: const Color(0xFF72519D), size: 30),
                          title: Text((selectedMethod == 'WALLET' ? card['wallet_name'] : card['bank_name']).toString(),
                            style: const TextStyle(color: Color(0xFF46365D), fontWeight: FontWeight.w900)),
                          subtitle: Text((card['label'] ?? '').toString(), style: const TextStyle(color: Color(0xFF756A83), fontSize: 10)),
                          trailing: selectedCardId == card['id'].toString()
                            ? const Icon(Icons.check_circle, color: Color(0xFF208C75))
                            : const Icon(Icons.chevron_right, color: Color(0xFF8063A6)),
                          onTap: submitted ? null : () => setSheetState(() => selectedCardId = card['id'].toString()),
                        ),
                      ),
                  ],
                  if (selectedCard != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: selectedMethod == 'WALLET'
                          ? const LinearGradient(colors: [Color(0xFFF4FFF1), Color(0xFFE2F4E7)])
                          : const LinearGradient(colors: [Color(0xFFF1F5FF), Color(0xFFE1E9FA)]),
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(color: const Color(0xFFD4D9E9)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            if (selectedMethod == 'WALLET' && _walletLogoFor((selectedCard['wallet_name'] ?? '').toString()).isNotEmpty)
                              Image.network(_walletLogoFor((selectedCard['wallet_name'] ?? '').toString()), width: 58, height: 38, fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(Icons.account_balance_wallet, color: Color(0xFF5B9A68), size: 30))
                            else
                              Icon(selectedMethod == 'WALLET' ? Icons.account_balance_wallet : Icons.account_balance,
                                color: const Color(0xFF68518E), size: 32),
                            const SizedBox(width: 8),
                            const Expanded(child: Text('ZOONL LIVE PAYMENT DETAILS',
                              style: TextStyle(color: Color(0xFF3F3557), fontWeight: FontWeight.w900, fontSize: 12))),
                          ]),
                          const Divider(color: Color(0x33806C9B)),
                          copyLine('Account Holder', (selectedCard['account_name'] ?? '').toString()),
                          if (selectedMethod == 'BANK_TRANSFER') ...[
                            copyLine('Bank Name', (selectedCard['bank_name'] ?? '').toString()),
                            copyLine('IBAN', (selectedCard['iban'] ?? '').toString()),
                            copyLine('Account Number', (selectedCard['account_number'] ?? '').toString()),
                          ] else ...[
                            copyLine('Wallet Name', (selectedCard['wallet_name'] ?? '').toString()),
                            copyLine('Mobile / Wallet Number', (selectedCard['wallet_number'] ?? '').toString()),
                          ],
                          if ((selectedCard['instructions'] ?? '').toString().trim().isNotEmpty)
                            Text((selectedCard['instructions'] ?? '').toString(),
                              style: const TextStyle(color: Color(0xFF645B73), fontSize: 10)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: submitted || submitting ? null : () async {
                        final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
                        if (picked != null) setSheetState(() => receipt = picked);
                      },
                      icon: const Icon(Icons.upload_file_rounded),
                      label: Text(receipt == null ? 'SELECT PAYMENT SCREENSHOT' : 'CHANGE PAYMENT SCREENSHOT'),
                    ),
                    if (receipt != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: const Color(0xFFF7F3FF), borderRadius: BorderRadius.circular(14)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.file(File(receipt!.path), height: 150, width: double.infinity, fit: BoxFit.contain),
                          ),
                          Text(receipt!.name, style: const TextStyle(color: Color(0xFF5B4B70), fontSize: 10)),
                        ]),
                      ),
                    ],
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: submitting || submitted || selectedAmount == null || receipt == null ? null : () async {
                        setSheetState(() { submitting = true; statusMessage = null; });
                        try {
                          final ext = receipt!.name.contains('.') ? receipt!.name.split('.').last.toLowerCase() : 'jpg';
                          final receiptPath = uid + '/' + DateTime.now().millisecondsSinceEpoch.toString() + '.' + ext;
                          await db.storage.from('topup-receipts-private').upload(
                            receiptPath,
                            File(receipt!.path),
                            fileOptions: FileOptions(contentType: receipt!.mimeType ?? 'image/jpeg', upsert: false),
                          );
                          final reference = 'UPLOAD-' + DateTime.now().millisecondsSinceEpoch.toString();
                          final result = await db.rpc('submit_manual_topup_request', params: {
                            'p_payment_channel_id': selectedCard['id'],
                            'p_amount_usd': selectedAmount,
                            'p_payment_reference': reference,
                            'p_receipt_path': receiptPath,
                          });
                          final data = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
                          setSheetState(() {
                            submitted = true;
                            submitting = false;
                            statusMessage = 'WAITING FOR VERIFICATION • ' +
                              (data['coins'] ?? totalCoins).toString() + ' Coins will be credited after approval.';
                          });
                          await _load();
                        } catch (error) {
                          setSheetState(() { submitting = false; statusMessage = 'Upload failed: ' + error.toString(); });
                        }
                      },
                      icon: submitting
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.verified_user_rounded),
                      label: Text(submitting ? 'SUBMITTING...' : 'CONFIRM PAYMENT UPLOAD'),
                    ),
                  ],
                  if (statusMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: submitted ? const Color(0xFFE0F5EA) : const Color(0xFFFFF1E3),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: submitted ? const Color(0xFF6BBE93) : const Color(0xFFE6B27D)),
                      ),
                      child: Text(statusMessage!, style: TextStyle(
                        color: submitted ? const Color(0xFF276B4C) : const Color(0xFF85512A),
                        fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ],
                  if (topupBadge.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Card(
                      color: const Color(0xFF6D4BA1),
                      child: ListTile(
                        leading: const Icon(Icons.verified_user_rounded, color: Colors.white),
                        title: const Text('OFFICIAL TOP-UP AGENT', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                        subtitle: Text('Agent ID #' + (topupBadge['official_topup_id'] ?? '').toString(), style: const TextStyle(color: Colors.white70)),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => const OfficialTopupAgentPortalScreen(),
                          ));
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatCompactBalance(String rawValue) {
    final amount = num.tryParse(rawValue.replaceAll(',', '').trim()) ?? 0;
    if (amount < 1000000) return amount.toStringAsFixed(0);
    final millions = amount / 1000000;
    return (millions == millions.roundToDouble()
        ? millions.toStringAsFixed(0)
        : millions.toStringAsFixed(1)) + 'M';
  }

  Widget _profileBalanceTile({
    required String title,
    required String subtitle,
    required String value,
    required String imageUrl,
    required VoidCallback onTap,
    required List<Color> gradient,
    required Color textColor,
    required Color subtitleColor,
    required Color borderColor,
    required ZoonlCurrencyKind fallbackKind,
  }) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            height: 108,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradient,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor, width: 1.3),
              boxShadow: const [
                BoxShadow(color: Color(0x2A1C1830), blurRadius: 10, offset: Offset(0, 4)),
              ],
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 39,
                  height: 39,
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => ZoonlCurrencyIcon(kind: fallbackKind, size: 34),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: textColor, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: .25)),
                      const SizedBox(height: 2),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: subtitleColor, fontSize: 9, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(_formatCompactBalance(value), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: textColor, fontSize: 18, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _profileMoneyCard({
    required String title,
    required String subtitle,
    required String value,
    required String imageUrl,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFF9F5FF),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFD8C6EB), width: 1.2),
            boxShadow: const [
              BoxShadow(color: Color(0x227D68B0), blurRadius: 12, offset: Offset(0, 4)),
            ],
          ),
          child: Row(
            children: [
              SizedBox(
                width: 58,
                height: 58,
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 40),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(
                      color: Color(0xFF57347E), fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: .7)),
                    const SizedBox(height: 3),
                    Text(subtitle, style: const TextStyle(color: Color(0xFF766A83), fontSize: 11)),
                    const SizedBox(height: 4),
                    Text(value, style: const TextStyle(
                      color: Color(0xFF49395F), fontSize: 21, fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Color(0xFF8B5CF6)),
            ],
          ),
        ),
      ),
    );
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  static const List<int> _dailyStarThresholds = <int>[
    10000, 50000, 200000, 1000000, 2000000,
  ];

  String _dailyStarTierTitle(int star) => switch (star) {
    3 => 'Rising Star',
    4 => 'Big Star',
    5 => 'Super Star',
    _ => '$star Star',
  };

  // Use the exact Star artwork uploaded to the existing public bucket.
  String _dailyStarBadgeFile(int star) => switch (star.clamp(0, 5).toInt()) {
    0 => '1796937204433.png',
    1 => '1796936987508.png',
    2 => '1796936991702.png',
    3 => '1796936999923.png',
    4 => '1796937232074.png',
    _ => '1796937003763.png',
  };

  String _dailyStarPattiFile(int star) => switch (star.clamp(1, 5).toInt()) {
    1 => '1796936898729.png',
    2 => '1796936974459.png',
    3 => '1796936979709.png',
    4 => '1796936982770.png',
    _ => '1796936970545.png',
  };

  String _dailyStarAssetUrl(String fileName) =>
      db.storage.from('zoonl-live-cosmetics').getPublicUrl('Room star/$fileName');

  Widget _dailyStarProfileCard() {
    final star = ((dailyStar['current_star'] as num?)?.toInt() ?? 0).clamp(0, 5).toInt();
    final coins = (dailyStar['total_coins'] as num?)?.toInt() ?? 0;
    final target = star >= 5 ? _dailyStarThresholds.last : _dailyStarThresholds[star];
    final previous = star == 0 ? 0 : _dailyStarThresholds[star - 1];
    final progress = star >= 5
        ? 1.0
        : ((coins - previous) / (target - previous)).clamp(0.0, 1.0).toDouble();
    final remaining = (target - coins).clamp(0, target);
    return GestureDetector(
      onTap: _showDailyStarProfileHistory,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF35233E), Color(0xFF1C2039), Color(0xFF30203B)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFFFD66E).withOpacity(.65)),
          boxShadow: const [
            BoxShadow(color: Color(0x33201032), blurRadius: 12, offset: Offset(0, 5)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('DAILY STAR • AUTO PROGRESS',
                    style: TextStyle(color: Color(0xFFFFD66E), fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: .6)),
                ),
                const Icon(Icons.history_rounded, color: Colors.white70, size: 18),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 112,
                  height: 42,
                  child: ColorFiltered(
                    colorFilter: star == 0
                        ? const ColorFilter.matrix(<double>[
                            .2126,.7152,.0722,0,0,
                            .2126,.7152,.0722,0,0,
                            .2126,.7152,.0722,0,0,
                            0,0,0,1,0,
                          ])
                        : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                    child: Image.network(
                      _dailyStarAssetUrl(_dailyStarPattiFile(star == 0 ? 1 : star)),
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(star >= 3 ? '$star STAR • ${_dailyStarTierTitle(star).toUpperCase()}' : '$star STAR',
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 3),
                      Text(
                        star == 5 ? '2,000,000 coins reached' : '${remaining.toString()} coins to ${star + 1} Star',
                        style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text('${coins.toString()} / ${target.toString()} daily coins',
                        style: const TextStyle(color: Color(0xFFFFD66E), fontSize: 10, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),

              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: Colors.white24,
                valueColor: const AlwaysStoppedAnimation(Color(0xFFFFD66E)),
              ),
            ),
            const SizedBox(height: 7),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(star == 5 ? 'MAXIMUM STAR REACHED' : '${(progress * 100).round()}% COMPLETE',
                  style: const TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w800)),
                if (star == 5)
                  const Text('GENIE ENTRANCE UNLOCKED',
                    style: TextStyle(color: Color(0xFFD7A8FF), fontSize: 9, fontWeight: FontWeight.w900)),
                if (star < 5)
                  const Text('VIEW GIFT HISTORY  ›',
                    style: TextStyle(color: Color(0xFFFFD66E), fontSize: 9, fontWeight: FontWeight.w900)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDailyStarProfileHistory() async {
    final todayCoins = (dailyStar['total_coins'] as num?)?.toInt() ?? 0;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF171321),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .82,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('DAILY STAR • COMPLETE GIFT HISTORY',
                  style: TextStyle(color: Color(0xFFFFD66E), fontWeight: FontWeight.w900, fontSize: 14)),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    const Text('PATTI PROGRESS • TODAY (UTC)',
                      style: TextStyle(color: Color(0xFFFFD66E), fontWeight: FontWeight.w900, fontSize: 11)),
                    const SizedBox(height: 7),
                    for (var index = 0; index < _dailyStarThresholds.length; index++)
                      Builder(builder: (context) {
                        final milestone = _dailyStarThresholds[index];
                        final completed = todayCoins >= milestone;
                        final left = (milestone - todayCoins).clamp(0, milestone);
                        final tier = index + 1;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFF292137),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: completed ? const Color(0xFFFFD66E) : Colors.white12),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 82, height: 28,
                                child: ColorFiltered(
                                  colorFilter: completed
                                      ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
                                      : const ColorFilter.matrix(<double>[
                                          .2126,.7152,.0722,0,0,
                                          .2126,.7152,.0722,0,0,
                                          .2126,.7152,.0722,0,0,
                                          0,0,0,1,0,
                                        ]),
                                  child: Image.network(
                                    _dailyStarAssetUrl(_dailyStarPattiFile(tier)),
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${_dailyStarTierTitle(tier)} • ${milestone.toString()} Coins',
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
                                    Text(completed ? 'Completed today' : '${left.toString()} coins remaining',
                                      style: const TextStyle(color: Colors.white60, fontSize: 10)),
                                  ],
                                ),
                              ),

                            ],
                          ),
                        );
                      }),
                    const SizedBox(height: 12),
                    const Text('GIFT RECORDS • ALL DAYS',
                      style: TextStyle(color: Color(0xFFFFD66E), fontWeight: FontWeight.w900, fontSize: 11)),
                    if (dailyStarRecords.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: Text('No gift history yet.', style: TextStyle(color: Colors.white70))),
                      ),
                    for (final row in dailyStarRecords)
                      Builder(builder: (context) {
                        final time = DateTime.tryParse(row['created_at']?.toString() ?? '')?.toLocal();
                        final bonus = (row['bonus_diamonds'] as num?)?.toInt() ?? 0;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFD66E)),
                          title: Text('${row['gift_name']} • ${row['coins_spent']} Coins',
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                          subtitle: Text(
                            '${row['sender_name']} → ${profile['display_name'] ?? 'Host'} • ${row['day_utc']} • ${time == null ? '' : time.toString().substring(11, 16)} • Total ${row['total_coins_after']} • ${row['star_after']} Star',
                            style: const TextStyle(color: Colors.white60, fontSize: 10)),
                          trailing: Text(bonus > 0 ? '+${bonus} Diamonds' : 'Logged',
                            style: const TextStyle(color: Color(0xFFFFD66E), fontSize: 10, fontWeight: FontWeight.w900)),
                        );
                      }),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileLoading() => const Center(
    child: SizedBox(
      width: 190,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('ZOONL LIVE', style: TextStyle(
            color: Color(0xFFBFA0E8), fontSize: 17,
            fontWeight: FontWeight.w900, letterSpacing: 1.8,
          )),
          SizedBox(height: 12),
          LinearProgressIndicator(minHeight: 2, color: Color(0xFFBFA0E8)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (loading) return _profileLoading();
    if (error != null) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(error!, style: const TextStyle(color: Colors.white)), ElevatedButton(onPressed: _load, child: const Text('Retry'))]));
    final name = (profile['display_name'] ?? publicProfile['display_name'] ?? publicProfile['username'] ?? 'ZOONL User').toString();
    final avatar = (profile['avatar_url'] ?? publicProfile['avatar_url'] ?? '').toString();
    final profileBackground = (profile['profile_background_url'] ?? '').toString();
    final zoonlId = (publicProfile['zoonl_id'] ?? 'Not assigned').toString();
    final tabs = {'Friends': friends, 'Followers': followers, 'Following': following};
    final people = tabs[selectedList]!;
    return Container(
      color: ZoonlTheme.background,
      child: RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
      const Align(
        alignment: Alignment.centerLeft,
        child: Text('MY PROFILE', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
      ),
      const SizedBox(height: 4),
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
              )
            : null,        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xFFD8C6EB))),
        foregroundDecoration: BoxDecoration(
          image: DecorationImage(
            image: NetworkImage(_defaultProfileOuterFrameUrl),
            fit: BoxFit.fill,
            onError: (_, __) {},
          ),
        ),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const SizedBox(width: 44),
            SizedBox(
              width: 124,
              height: 124,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircleAvatar(radius: 43, backgroundColor: const Color(0xFFBBA6F5),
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
                  if (topupBadge.isNotEmpty)
                    Positioned(right: 2, bottom: 4, child: Container(
                      width: 30, height: 30,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFFFFE1A8), Color(0xFFB88AE8), Color(0xFF8BD9E8)]),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [BoxShadow(color: Color(0x887B55A8), blurRadius: 8)],
                      ),
                      child: const Icon(Icons.verified_rounded, color: Color(0xFF50366F), size: 19),
                    )),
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
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: _profileThemeEnabled
                  ? const [
                      BoxShadow(color: Color(0xAA9A69FF), blurRadius: 22, spreadRadius: 2),
                      BoxShadow(color: Color(0x6673DFFF), blurRadius: 12, spreadRadius: 1),
                    ]
                  : const [],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (_profileThemeEnabled)
                  Positioned.fill(
                    child: Opacity(
                      opacity: .72,
                      child: Image.network(
                        _profileInnerThemeFrameUrl,
                        fit: BoxFit.fill,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                            Text(name, style: TextStyle(
                              color: vvipMembership.isNotEmpty ? const Color(0xFF9BCBFF)
                                  : svipMembership.isNotEmpty ? const Color(0xFFFF3154) : Colors.white,
                              fontSize: 24, fontWeight: FontWeight.bold,
                              shadows: vvipMembership.isNotEmpty
                                  ? const [Shadow(color: Color(0xFF4D8DFF), blurRadius: 14), Shadow(color: Color(0xFFBCEBFF), blurRadius: 5)]
                                  : svipMembership.isNotEmpty
                                      ? const [Shadow(color: Color(0xFFFF3154), blurRadius: 14), Shadow(color: Color(0xFFFFB1BE), blurRadius: 5)]
                                      : const [Shadow(color: Color(0xCC10091D), blurRadius: 6, offset: Offset(0, 2)),
                                          Shadow(color: Color(0x887E4DB8), blurRadius: 10)])),
                            Builder(builder: (context) {
                              final admin = officialRoleBadges['admin'] is Map
                                  ? Map<String, dynamic>.from(officialRoleBadges['admin']) : <String, dynamic>{};
                              final agency = officialRoleBadges['agency'] is Map
                                  ? Map<String, dynamic>.from(officialRoleBadges['agency']) : <String, dynamic>{};
                              final publicId = topupBadge['official_topup_id']?.toString()
                                  ?? admin['public_id']?.toString()
                                  ?? agency['public_id']?.toString();
                              final label = topupBadge.isNotEmpty
                                  ? 'ZOONL LIVE • OFFICIAL TOP-UP AGENT'
                                  : admin.isNotEmpty ? (admin['label'] ?? 'ZOONL LIVE • OFFICIAL ADMIN').toString()
                                  : agency.isNotEmpty ? 'ZOONL LIVE • ${agency['agency_name'] ?? 'OFFICIAL AGENCY'}'
                                  : '';
                              return Column(children: [
                                Text(publicId != null
                                    ? 'ID: $publicId  •  ${profile['country'] ?? 'Country not set'}'
                                    : 'ZOONL ID: $zoonlId  •  ${profile['country'] ?? 'Country not set'}',
                                  style: const TextStyle(color: Color(0xFFF4EFFA), fontWeight: FontWeight.w700)),
                                if (label.isNotEmpty) ZoonlOfficialRoleBadge(label: label, publicId: publicId),
                              ]);
                            }),
                            Builder(builder: (context) {
                              final seen = DateTime.tryParse(publicProfile['last_seen_at']?.toString() ?? '');
                              final joined = DateTime.tryParse(profile['created_at']?.toString() ?? '');
                              final online = seen != null && DateTime.now().toUtc().difference(seen.toUtc()).inMinutes < 2;
                              final liveNow = publicProfile['is_live'] == true;
                              String ago(DateTime? value) {
                                if (value == null) return 'Not available';
                                final diff = DateTime.now().toUtc().difference(value.toUtc());
                                if (diff.inDays > 0) return diff.inDays.toString() + 'd ago';
                                if (diff.inHours > 0) return diff.inHours.toString() + 'h ago';
                                if (diff.inMinutes > 0) return diff.inMinutes.toString() + 'm ago';
                                return 'just now';
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Text(
                                  (liveNow ? '● LIVE NOW' : (online ? '● ONLINE' : '● OFFLINE • ' + ago(seen))) +
                                      '  •  Joined ' + ago(joined),
                                  style: TextStyle(color: liveNow ? Colors.redAccent : (online ? Colors.greenAccent : Colors.white70), fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                              );
                            }),
                            if ((profile['bio'] ?? publicProfile['bio'] ?? '').toString().isNotEmpty)
                              Padding(padding: const EdgeInsets.only(top: 10), child: Text((profile['bio'] ?? publicProfile['bio']).toString(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))),
                  
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _stat('Friends', friends.length, () => _showConnections('Friends', friends)), _stat('Followers', followers.length, () => _showConnections('Followers', followers)), _stat('Following', following.length, () => _showConnections('Following', following)),
          ]),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const UserLevelDesignScreen(),
                  ));
                },
                child: _levelSticker(
                label: 'USER LEVEL',
                level: profile['user_level'] ?? 1,
                colors: const [Color(0xFF8A72B5), Color(0xFFB9A4D2), Color(0xFFE8DDF3)],
                rim: const Color(0xFFB9A4D2),
                marker: Icons.workspace_premium_rounded,
                compact: true,
                ),
              ),
              if (profile['is_verified'] == true)
                Tooltip(
                  message: 'Host ID verification approved',
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E9B72).withOpacity(.16),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF66D7AE), width: 1.2),
                    ),
                    child: const Icon(Icons.verified_rounded, color: Color(0xFF66D7AE), size: 22),
                  ),
                ),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const ReceiverRoundLevelScreen(),
                  ));
                },
                child: _levelSticker(
                label: (talentTierData['name'] ?? 'TALENT / CROWN').toString(),
                level: profile['talent_level'] ?? 1,
                colors: [
                  _levelHexColor(talentTierData['gradient_from'], const Color(0xFFFB7185)),
                  _levelHexColor(talentTierData['gradient_to'], const Color(0xFFE11D48)),
                ],
                rim: _levelHexColor(talentTierData['rim_color'], const Color(0xFFFDE047)),
                marker: _talentShapeIcon(talentTierData['shape']?.toString() ?? 'heart'),
                ),
              ),
              if ((profile['vip_tier'] ?? '').toString().isNotEmpty)
                _levelPill('VIP', profile['vip_tier'], const Color(0xFFF08AC8)),
              if (vvipMembership.isNotEmpty)
                Tooltip(message: 'VVIP membership active', child: Image.network(
                  'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796897553566.png',
                  width: 42, height: 42, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Text('VVIP', style: TextStyle(color: Color(0xFFFF806F), fontWeight: FontWeight.w900, fontSize: 10)),
                ))
              else if (svipMembership.isNotEmpty)
                Tooltip(message: 'SVIP membership active', child: Image.network(
                  'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796898010630.png',
                  width: 40, height: 40, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Text('SVIP', style: TextStyle(color: Color(0xFFC9A0FF), fontWeight: FontWeight.w900, fontSize: 10)),
                )),
            ],
          ),
          if ((talentLevelData['tier'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Talent tier: ${talentLevelData['tier']}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ),
        ]),
      ),
      Container(
        margin: const EdgeInsets.only(top: 10, bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFF2E8FF), Color(0xFFE7F7FF)]),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFD8C6EB), width: 1.2),
        ),
        child: Row(children: [
          Image.network(_profileInnerThemeFrameUrl, width: 54, height: 54, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(Icons.auto_awesome, color: Color(0xFF8B5CF6), size: 34)),
          const SizedBox(width: 10),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('PROFILE THEMES', style: TextStyle(color: Color(0xFF573B78), fontWeight: FontWeight.w900, fontSize: 12)),
            SizedBox(height: 3),
            Text('Purple Crystal Inner Frame', style: TextStyle(color: Color(0xFF65547B), fontSize: 11)),
            Text('Permanent outer frame stays in place.', style: TextStyle(color: Color(0xFF806F95), fontSize: 9)),
          ])),
          Switch.adaptive(value: _profileThemeEnabled, onChanged: (_) => _toggleProfileTheme(),
            activeColor: const Color(0xFF8B5CF6)),
        ]),
      ),
      if (isOwner) ...[
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF55377C), Color(0xFF7C59A5), Color(0xFF329F9B)]),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFFFE4B1), width: 1.3),
            boxShadow: const [BoxShadow(color: Color(0x33704C9B), blurRadius: 14, offset: Offset(0, 5))],
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            leading: const CircleAvatar(
              backgroundColor: Color(0xFFFFE7B6),
              child: Icon(Icons.admin_panel_settings_rounded, color: Color(0xFF55377C)),
            ),
            title: const Text('OWNER MANAGEMENT CENTER',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
            subtitle: const Text('Platform controls • Agencies • Users • Top-ups • Security',
              style: TextStyle(color: Colors.white70, fontSize: 10)),
            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const RolePortalGateScreen(),
            )),
          ),
        ),
      ],
      Row(
        children: [
          _profileBalanceTile(
            title: 'TOP UP',
            subtitle: 'Beans Balance',
            value: (wallet['coins'] ?? profile['coins'] ?? 0).toString(),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796822784488.png',
            onTap: _openTopUpOptions,
            gradient: const [Color(0xFFFFE7A2), Color(0xFFFFC05C), Color(0xFFFF9855)],
            textColor: const Color(0xFF5D3513),
            subtitleColor: const Color(0xFF80501E),
            borderColor: const Color(0xFFFFD98B),
            fallbackKind: ZoonlCurrencyKind.coins,
          ),
          const SizedBox(width: 9),
          _profileBalanceTile(
            title: 'DIAMOND BALANCE',
            subtitle: 'Your earned Diamonds',
            value: (wallet['diamonds'] ?? 0).toString(),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796822950882.png',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const EarningsScreen(),
            )),
            gradient: const [Color(0xFFFFC2CA), Color(0xFFE96D82), Color(0xFFB83B5A)],
            textColor: Colors.white,
            subtitleColor: const Color(0xFFFFE9ED),
            borderColor: const Color(0xFFFFD5DD),
            fallbackKind: ZoonlCurrencyKind.diamonds,
          ),
        ],
      ),
      const SizedBox(height: 10),
      _section('SVIP / VVIP MEMBERSHIPS'),
      Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF7650A8), Color(0xFFB45B91), Color(0xFF367F9E)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFFFD8EF), width: 1.5),
          boxShadow: const [
            BoxShadow(color: Color(0x33704C9B), blurRadius: 12, offset: Offset(0, 5)),
          ],
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          leading: Container(
            width: 56,
            height: 52,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFE2EF), Color(0xFFE0D1FF), Color(0xFFCFF2FF)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFFD8EF), width: 1.4),
              boxShadow: const [
                BoxShadow(color: Color(0x557B55A8), blurRadius: 9, offset: Offset(0, 3)),
              ],
            ),
            child: Image.network(
              'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796897553566.png',
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(Icons.workspace_premium_rounded, color: Color(0xFF9B5AC5), size: 32),
            ),
          ),
          title: const Text('SVIP & VVIP Store',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          subtitle: Text('SVIP: ${svipMembership.isEmpty ? 'Not active' : 'Active'} • VVIP: ${vvipMembership.isEmpty ? 'Not active' : 'Active'}',
            style: const TextStyle(color: Color(0xE0FFFFFF), fontSize: 10)),
          trailing: const Icon(Icons.chevron_right, color: Color(0xFFFFE1A2)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const SvipStoreScreen(),
          )).then((_) => _load()),
        ),
      ),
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
            () => _openCosmeticCatalog(bagOnly: false),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_store.jpeg.png'),
          _profileFolder(Icons.inventory_2_rounded, 'My Bag', const Color(0xFF35AFA8),
            () => _openCosmeticCatalog(bagOnly: true),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_my_bag.jpeg.png'),
          if (topupBadge.isNotEmpty)
             _profileFolder(Icons.business_rounded, 'Agency Portal', const Color(0xFFB98BE8),
               () => Navigator.of(context).push(MaterialPageRoute<void>(
                 builder: (_) => const OfficialAgencyPortalScreen(),
               ))),
           if (topupBadge.isNotEmpty)
             _profileFolder(Icons.verified_user_rounded, 'Top-up Agent Portal', const Color(0xFF55AFA8),
               () => Navigator.of(context).push(MaterialPageRoute<void>(
                 builder: (_) => const OfficialTopupAgentPortalScreen(),
               ))),
           _profileFolder(Icons.verified_rounded, 'Official Host Agencies', const Color(0xFF7C69D8),
             () => Navigator.of(context).push(MaterialPageRoute<void>(
               builder: (_) => const OfficialAgencyDirectoryScreen(agencyType: 'host'),
             ))),
           _profileFolder(Icons.live_tv_rounded, 'Host Portal', const Color(0xFF6F9ED5),
             () => Navigator.of(context).push(MaterialPageRoute<void>(
               builder: (_) => const OfficialHostPortalScreen(),
             ))),
           _profileFolder(Icons.workspace_premium_rounded, 'My Level', const Color(0xFFE4A94E),
            () => Navigator.of(context).push<void>(MaterialPageRoute<void>(
              builder: (_) => const UserLevelDesignScreen(),
            )),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_my_level.jpeg.png'),
          _profileFolder(Icons.auto_awesome_rounded, 'Frames', const Color(0xFFCE79D8),
            () => _openCosmeticCatalog(bagOnly: false, category: 'AVATAR_FRAME'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_frames.jpeg.png'),
          _profileFolder(Icons.wallpaper_rounded, 'Backgrounds', const Color(0xFF5D9ED8),
            () => _openCosmeticCatalog(bagOnly: false, category: 'PROFILE_BG'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_backgrounds.jpeg.png'),
          _profileFolder(Icons.directions_run_rounded, 'Entry Effects', const Color(0xFFE58D59),
            () => _openCosmeticCatalog(bagOnly: false, category: 'ENTRY_EFFECT'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_entry_effects.jpeg.png'),
          _profileFolder(Icons.verified_rounded, 'ID Badges', const Color(0xFF4CAFA1),
            () => _openCosmeticCatalog(bagOnly: false, category: 'ID_BADGE'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_id_badges.jpeg.png'),
          _profileFolder(Icons.chat_bubble_rounded, 'Chat Bubbles', const Color(0xFF7F8EDB),
            () => _openCosmeticCatalog(bagOnly: false, category: 'CHAT_BUBBLE'),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_chat_bubbles.jpeg.png'),
          _profileFolder(Icons.folder_rounded, 'Earning', const Color(0xFF42AFA7),
            () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const EarningsScreen(),
            )),
            imageUrl: 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796823181835.png'),
        ],
      ),


    ])));
  }

  Widget _profileFolder(
    IconData icon,
    String label,
    Color color,
    VoidCallback onTap, {
    String? imageUrl,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(17),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.92),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: color.withOpacity(.52), width: 1.1),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(.18),
              blurRadius: 14,
              spreadRadius: .4,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
            width: 48,
            height: 48,
            child: imageUrl != null
                ? Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    cacheWidth: 192,
                    errorBuilder: (_, __, ___) => Icon(icon, color: color, size: 28),
                  )
                : Icon(icon, color: color, size: 25),
          ),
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

  List<Color> _levelGradientColors(dynamic value, List<Color> fallback) {
    final matches = RegExp(r'#[0-9A-Fa-f]{6}').allMatches(value?.toString() ?? '');
    final parsed = matches.map((match) {
      final hex = match.group(0)!.substring(1);
      return Color(int.parse(hex, radix: 16) | 0xFF000000);
    }).toList();
    if (parsed.isEmpty) return fallback;
    if (parsed.length == 1) return [parsed.first, parsed.first];
    return parsed.length > 3 ? parsed.take(3).toList() : parsed;
  }

  Widget _levelSticker({
    required String label,
    required dynamic level,
    required List<Color> colors,
    required Color rim,
    required IconData marker,
    bool compact = false,
  }) {
    if (label.toUpperCase() == 'USER LEVEL') {
      final levelNumber = (int.tryParse(level.toString()) ?? 1).clamp(1, 100);
      final row = userLevelRows.firstWhere(
        (item) => (item['level'] as num?)?.toInt() == levelNumber,
        orElse: () => <String, dynamic>{},
      );
      return ZoonlUserLevelSticker(level: levelNumber, row: row, compact: compact);
    }
    final base = colors.isNotEmpty ? colors.first : const Color(0xFF8B78B8);
    final middle = colors.length > 1 ? colors[1] : base;
    final accent = colors.length > 2 ? colors.last : middle;
    final width = compact ? 68.0 : 76.0;    final height = compact ? 23.0 : 26.0;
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

  String _userLevelBadgeUrl(int level) => '';

  IconData _talentShapeIcon(String shape) {
    switch (shape.trim().toLowerCase()) {
      case 'heart':
      case 'love':
        return Icons.favorite_rounded;
      case 'star':
        return Icons.star_rounded;
      case 'crown':
      case 'royal':
        return Icons.workspace_premium_rounded;
      case 'shield':
        return Icons.shield_rounded;
      case 'diamond':
        return Icons.diamond_rounded;
      case 'flame':
      case 'fire':
        return Icons.local_fire_department_rounded;
      case 'flower':
      case 'blossom':
        return Icons.local_florist_rounded;
      case 'bolt':
      case 'lightning':
        return Icons.bolt_rounded;
      case 'moon':
        return Icons.nightlight_round;
      case 'sun':
        return Icons.wb_sunny_rounded;
      case 'butterfly':
        return Icons.flutter_dash_rounded;
      default:
        return Icons.favorite_rounded;
    }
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

  Widget _levelPill(String label, dynamic level, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(color: color.withOpacity(.16), borderRadius: BorderRadius.circular(18), border: Border.all(color: color.withOpacity(.8))),
    child: Text('$label  ${level.toString()}', style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12)),
  );

  Widget _stat(String label, int value, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Column(children: [
      Text('$value', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
      Text(label, style: const TextStyle(color: Colors.white70)),
    ]),
  );

  void _showConnections(String title, List<Map<String, dynamic>> people) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF172234),
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .58,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            Expanded(
              child: people.isEmpty
                  ? const Center(child: Text('No users in this list yet.', style: TextStyle(color: Colors.white70)))
                  : ListView.builder(
                      itemCount: people.length,
                      itemBuilder: (_, index) {
                        final person = people[index];
                        final avatar = (person['avatar_url'] ?? '').toString();
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                            child: avatar.startsWith('http') ? null : const Icon(Icons.person),
                          ),
                          title: Text((person['display_name'] ?? person['username'] ?? 'ZOONL User').toString(), style: const TextStyle(color: Colors.white)),
                          subtitle: Text('ID: ' + (person['zoonl_id'] ?? '').toString(), style: const TextStyle(color: Colors.white60)),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => PublicUserProfileScreen(initialUser: person),
                            ));
                          },
                        );
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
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
        final ownedRows = await db.from('zoonl_live_user_baggage')
            .select('zoonl_item_code,item_type,is_equipped,expires_at')
            .eq('user_id', userId)
            .eq('project_name', 'ZOONL LIVE')
            .order('created_at', ascending: false);
        final nowUtc = DateTime.now().toUtc();
        final owned = ownedRows.where((row) {
          final expiry = DateTime.tryParse(row['expires_at']?.toString() ?? '');
          return expiry == null || expiry.isAfter(nowUtc);
        }).toList();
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
            prefixIcon: ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 24),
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

  Future<void> _itemAction(Map<String, dynamic> item) async {    if (busy) return;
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
                                      icon: const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 24),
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