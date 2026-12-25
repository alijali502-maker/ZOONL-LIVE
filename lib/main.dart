import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:livekit_client/livekit_client.dart' as livekit;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgresChangeEvent, PostgresChangeFilter, PostgresChangeFilterType;

import 'app_entry.dart' as entry;
import 'core/app_config.dart';
import 'core/backend.dart';
import 'core/zoonl_theme.dart';
import 'profile_edit_screen.dart';
import 'profile_social_wallet_screen.dart' show ProfileSocialWalletScreen;
import 'cashout_screen.dart';
import 'feature_hub_screen.dart';
import 'settings_center_screen.dart';
import 'user_search_screen.dart';
import 'svip_store_screen.dart';
import 'features/live_screen.dart';
import 'private_inbox_screen.dart';
import 'features/short_video_screen.dart';
import 'svga_effects_test_lab_screen.dart';
import 'support_ai_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Backend.initialize(
    supabaseUrl: AppConfig.supabaseUrl,
    supabaseAnonKey: AppConfig.supabaseAnonKey,
  );

  runApp(const entry.ZoonlEntryApp());
}

class ZoonlApp extends StatelessWidget {
  const ZoonlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZOONL LIVE',
      debugShowCheckedModeBanner: false,
      theme: ZoonlTheme.dark,
      home: const ZoonlMainShell(),
    );
  }
}

enum ZoonlAppMode {
  test,
  live,
}

class ZoonlStore extends ChangeNotifier {
  static final ZoonlStore instance = ZoonlStore._internal();

  ZoonlStore._internal() {
    _initDefaults();
    _startGlobalTicker();
  }

  static const String ownerId = '10001';

  // TEST is the safe initial mode. LIVE transactions require server integration.
  ZoonlAppMode appMode = ZoonlAppMode.live;

  bool get isTestMode => appMode == ZoonlAppMode.test;
  bool get isLiveMode => appMode == ZoonlAppMode.live;

  // Public ID is never proof of Owner authority.
  bool get isOwner => currentUser['isOwner'] == true;

  bool get canUseLocalTestTransactions => isTestMode;

  Map<String, dynamic> currentUser = <String, dynamic>{
    'id': '',
    'name': '',
    'trustedRole': 'USER',
    'isVerifiedStreamer': false,
    'streamerId': '',
    'level': 1,
    'sentCoins': 0,
    'coins': 0,
    'diamonds': 0,
    'walletBalance': 0.0,
    'vipTier': 'NONE',
    'isNewId': false,
    'trialExpiresAt': null,
    'friendListPublic': true,
    'linkedAccounts': <String>[],
    'payoutLocked': true,
    'payoutMethod': '',
    'payoutAccount': '',
    'registrationType': 'USER',
    'approved': false,
    'isLive': false,
    'liveMode': 'VIDEO',
    'offlineSince': null,
  };

  final Set<String> _ownerPermanentBannedIds = <String>{};
  final Map<String, String> _ownerBanReasons = <String, String>{};

  final Map<String, Map<String, dynamic>> adminAccounts =
      <String, Map<String, dynamic>>{};

  List<Map<String, dynamic>> memberships = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> agencyApplications =
      <Map<String, dynamic>>[];

  String officialHostingEmail = 'hosting@zoonllive.com';
  String officialHostingContact = '';
  String supportEmail = 'support@zoonllive.com';
  String supportContact = '';

  final List<Map<String, dynamic>> ownerRewardLibrary =
      <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'r1',
      'type': 'Frame',
      'name': 'Sovereign Gold Crown Frame',
      'rarity': 'Mythic',
    },
    <String, dynamic>{
      'id': 'r2',
      'type': 'Entry',
      'name': 'Phantom Dragon Sovereign Entry',
      'rarity': 'Mythic',
    },
    <String, dynamic>{
      'id': 'r3',
      'type': 'Background',
      'name': 'Royal Eclipse Back-Aura',
      'rarity': 'VIP',
    },
    <String, dynamic>{
      'id': 'r4',
      'type': 'Frame',
      'name': 'Crimson Phoenix Frame',
      'rarity': 'Legendary',
    },
    <String, dynamic>{
      'id': 'r5',
      'type': 'Entry',
      'name': 'Golden Meteor Arrival',
      'rarity': 'Legendary',
    },
  ];

  final List<Map<String, dynamic>> backupStore =
      <Map<String, dynamic>>[];

  final List<Map<String, dynamic>> streamers =
      <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> shortVideos =
      <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> privateRooms =
      <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> inboxMessages =
      <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> friendsList =
      <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> adminAssignedStreamers =
      <Map<String, dynamic>>[];

  final List<Map<String, dynamic>> _giftTickerQueue =
      <Map<String, dynamic>>[];

  Map<String, dynamic>? activeGlobalGiftBanner;
  Timer? _tickerTimer;
  Map<String, dynamic>? pendingNewIdWelcome;

  /// Public wrapper so UI code can refresh listeners
  /// (notifyListeners is protected outside the class).
  void refresh() => notifyListeners();

  void setAppMode(ZoonlAppMode mode) {
    if (appMode == mode) return;

    appMode = mode;
    notifyListeners();
  }

  void setAuthenticatedUser(Map<String, dynamic> user) {
    currentUser = <String, dynamic>{
      'id': user['id']?.toString() ?? '',
      'name': user['name']?.toString() ?? '',
      // Role is copied only from the server-verified Owner flag.
      'trustedRole': user['isOwner'] == true
          ? 'OWNER'
          : (user['trustedRole']?.toString() ?? 'USER'),
      'isOwner': user['isOwner'] == true,
      'isVerifiedStreamer': user['isVerifiedStreamer'] == true,
      'streamerId': user['streamerId']?.toString() ?? '',
      'level': (user['level'] as num?)?.toInt() ?? 1,
      'sentCoins': (user['sentCoins'] as num?)?.toInt() ?? 0,
      'coins': (user['coins'] as num?)?.toInt() ?? 0,
      'diamonds': (user['diamonds'] as num?)?.toInt() ?? 0,
      'walletBalance':
          (user['walletBalance'] as num?)?.toDouble() ?? 0.0,
      'vipTier': user['vipTier']?.toString() ?? 'NONE',
      'isNewId': user['isNewId'] == true,
      'trialExpiresAt': user['trialExpiresAt'],
      'friendListPublic': user['friendListPublic'] != false,
      'linkedAccounts':
          List<String>.from(user['linkedAccounts'] ?? <String>[]),
      'payoutLocked': user['payoutLocked'] != false,
      'payoutMethod': user['payoutMethod']?.toString() ?? '',
      'payoutAccount': user['payoutAccount']?.toString() ?? '',
      'registrationType':
          user['registrationType']?.toString() ?? 'USER',
      'approved': user['approved'] == true,
      'isLive': user['isLive'] == true,
      'liveMode': user['liveMode']?.toString() ?? 'VIDEO',
      'offlineSince': user['offlineSince'],
    };

    notifyListeners();
  }

  void syncRemoteLists(
    List<dynamic> rawMemberships,
    List<dynamic> rawApps,
  ) {
    memberships = _convertMaps(rawMemberships);
    agencyApplications = _convertMaps(rawApps);
    notifyListeners();
  }

  List<Map<String, dynamic>> _convertMaps(List<dynamic> source) {
    return source.map((dynamic item) {
      if (item is Map<String, dynamic>) return item;
      if (item is Map) return Map<String, dynamic>.from(item);
      throw FormatException('Invalid list item: $item');
    }).toList();
  }

  void _initDefaults() {
    // No sample users, fake Coins, fake gifts, or fabricated wallet records.
    // TEST mode uses only explicitly entered test data.
    memberships = <Map<String, dynamic>>[];
    agencyApplications = <Map<String, dynamic>>[];
    streamers.clear();
    shortVideos.clear();
    privateRooms.clear();
    inboxMessages.clear();
    friendsList.clear();
    adminAssignedStreamers.clear();
    backupStore.clear();
  }

  void _startGlobalTicker() {
    _tickerTimer?.cancel();
    _tickerTimer = Timer.periodic(
      const Duration(seconds: 5),
      (Timer timer) {
        if (_giftTickerQueue.isNotEmpty) {
          activeGlobalGiftBanner = _giftTickerQueue.removeAt(0);
        } else {
          activeGlobalGiftBanner = null;
        }
        notifyListeners();
      },
    );
  }

  bool isPermanentlyBannedByOwner(String targetId) {
    return _ownerPermanentBannedIds.contains(targetId);
  }

  String? ownerBanReason(String targetId) {
    return _ownerBanReasons[targetId];
  }

  void ownerPermanentBan(
    String targetId, {
    String reason = 'Rule violation / Fraud',
  }) {
    if (!isOwner || targetId == ownerId || targetId.trim().isEmpty) {
      return;
    }

    _ownerPermanentBannedIds.add(targetId);
    _ownerBanReasons[targetId] = reason;

    streamers.removeWhere(
      (Map<String, dynamic> streamer) =>
          streamer['userId']?.toString() == targetId ||
          streamer['id']?.toString() == targetId,
    );

    notifyListeners();
  }

  void registerNewIdWithTrial({
    required String newId,
    required String name,
    required bool asStreamer,
  }) {
    final String cleanId = newId.trim();
    final String cleanName = name.trim();

    if (cleanId.isEmpty ||
        cleanName.isEmpty ||
        cleanId == ownerId ||
        isPermanentlyBannedByOwner(cleanId)) {
      return;
    }

    final DateTime expiry =
        DateTime.now().add(const Duration(days: 5));

    final String autoStreamerCode = asStreamer
        ? 'ST-${Random().nextInt(89999) + 10000}'
        : '';

    currentUser = <String, dynamic>{
      'id': cleanId,
      'name': cleanName,
      'trustedRole': 'USER',
      'isVerifiedStreamer': asStreamer,
      'streamerId': autoStreamerCode,
      'level': 1,
      'sentCoins': 0,
      'coins': 0,
      'diamonds': 0,
      'walletBalance': 0.0,
      'vipTier': 'NONE',
      'isNewId': true,
      'trialExpiresAt': expiry.toIso8601String(),
      'friendListPublic': true,
      'linkedAccounts': <String>[],
      'payoutLocked': true,
      'payoutMethod': '',
      'payoutAccount': '',
      'registrationType': asStreamer ? 'DIRECT' : 'USER',
      'approved': false,
      'isLive': false,
      'liveMode': 'VIDEO',
      'offlineSince': null,
    };

    pendingNewIdWelcome = <String, dynamic>{
      'title': 'ZOONL LIVE Welcome',
      'subtitle': 'Your account trial is active for 5 days.',
      'items': <String>[
        '5D Frame',
        '5D Special Entry',
        '5D SVIP',
        '5D Background Aura',
      ],
    };

    notifyListeners();
  }

  void checkTrialExpiryAndMoveToBackup() {
    final dynamic rawExpiry = currentUser['trialExpiresAt'];
    if (rawExpiry is! String || rawExpiry.isEmpty) return;

    final DateTime? expiry = DateTime.tryParse(rawExpiry);
    if (expiry == null || DateTime.now().isBefore(expiry)) return;

    currentUser['vipTier'] = 'NONE';

    for (final Map<String, dynamic> item in backupStore) {
      if (item['fromTrial'] == true &&
          item['id'].toString().contains(
                currentUser['id'].toString(),
              )) {
        item['equipped'] = false;
        item['expiredToBackup'] = true;
      }
    }

    currentUser['trialExpiresAt'] = null;
    notifyListeners();
  }

  int resolveUserLevel(int sentCoins) {
    const List<int> thresholds = <int>[
      0, 50000, 100000, 160000, 230000,
      310000, 400000, 500000, 620000, 750000,
      1000000, 1300000, 1600000, 1900000, 2200000,
      2700000, 3200000, 3700000, 4200000, 4700000,
    ];

    if (sentCoins <= 0) return 1;

    for (int i = 1; i < thresholds.length; i++) {
      if (sentCoins < thresholds[i]) return i;
    }

    int level = 20;
    int accumulated = thresholds.last;

    while (level < 100) {
      final int step = level < 50 ? 1500000 : 3500000;
      if (sentCoins < accumulated + step) break;
      accumulated += step;
      level++;
    }

    return min(100, level);
  }

  Map<String, dynamic> resolveColorStar(int sentCoins) {
    if (sentCoins >= 2000000) {
      return <String, dynamic>{
        'stars': 5,
        'label': 'BIG STAR',
        'color': const Color(0xFFFF2E93),
      };
    } else if (sentCoins >= 1000000) {
      return <String, dynamic>{
        'stars': 4,
        'label': '4 STAR',
        'color': const Color(0xFFFF9100),
      };
    } else if (sentCoins >= 200000) {
      return <String, dynamic>{
        'stars': 3,
        'label': '3 STAR',
        'color': const Color(0xFF00E5FF),
      };
    } else if (sentCoins >= 50000) {
      return <String, dynamic>{
        'stars': 2,
        'label': '2 STAR',
        'color': const Color(0xFF35C6D0),
      };
    } else if (sentCoins >= 10000) {
      return <String, dynamic>{
        'stars': 1,
        'label': '1 STAR',
        'color': const Color(0xFFFFD54F),
      };
    }

    return <String, dynamic>{
      'stars': 0,
      'label': 'NO STAR',
      'color': Colors.white38,
    };
  }

  Map<String, dynamic> resolveStreamerCrownOrDemon(
    int sentCoins,
  ) {
    if (sentCoins < 30000) {
      return <String, dynamic>{
        'kind': 'HEART',
        'count': 1,
        'title': 'Mini Heart',
        'color': const Color(0xFFFF5C8A),
      };
    }

    if (sentCoins < 150000) {
      final int demonCount = sentCoins < 80000 ? 1 : 2;
      return <String, dynamic>{
        'kind': 'DEMON',
        'count': demonCount,
        'title': '$demonCount Demon',
        'color': const Color(0xFFFF3D57),
      };
    }

    int crown = 1;
    if (sentCoins >= 45000000) {
      crown = 40;
    } else if (sentCoins >= 35000000) {
      crown = 32;
    } else if (sentCoins >= 20000000) {
      crown = 24;
    } else if (sentCoins >= 10000000) {
      crown = 16;
    } else if (sentCoins >= 5000000) {
      crown = 10;
    } else if (sentCoins >= 2500000) {
      crown = 6;
    } else if (sentCoins >= 1000000) {
      crown = 3;
    } else if (sentCoins >= 500000) {
      crown = 2;
    }

    return <String, dynamic>{
      'kind': 'CROWN',
      'count': min(40, crown),
      'title': '$crown Crown',
      'color': const Color(0xFFFFD700),
    };
  }

  // Local gift accounting is permitted only in clearly marked TEST mode.
  // LIVE mode must use a trusted server transaction/RPC.
  bool sendGift({
    required Map<String, dynamic> streamer,
    required String giftName,
    required int giftCoins,
  }) {
    if (!isTestMode) return false;

    final String senderId =
        currentUser['id']?.toString() ?? '';

    if (senderId.isEmpty ||
        giftName.trim().isEmpty ||
        giftCoins <= 0 ||
        isPermanentlyBannedByOwner(senderId) ||
        !streamers.contains(streamer)) {
      return false;
    }

    final int currentCoins =
        (currentUser['coins'] as num?)?.toInt() ?? 0;

    if (currentCoins < giftCoins) return false;

    currentUser['coins'] = currentCoins - giftCoins;

    final int senderSentCoins =
        (currentUser['sentCoins'] as num?)?.toInt() ?? 0;
    currentUser['sentCoins'] = senderSentCoins + giftCoins;
    currentUser['level'] =
        resolveUserLevel(senderSentCoins + giftCoins);

    final int received =
        (streamer['receivedCoins'] as num?)?.toInt() ?? 0;
    streamer['receivedCoins'] = received + giftCoins;

    final int daily =
        (streamer['dailyReceiving'] as num?)?.toInt() ?? 0;
    streamer['dailyReceiving'] = daily + giftCoins;

    final double payoutGain = giftCoins * 0.65 / 100.0;
    final double streamerBalance =
        (streamer['walletBalance'] as num?)?.toDouble() ?? 0.0;
    streamer['walletBalance'] = streamerBalance + payoutGain;

    final List<Map<String, dynamic>> history = _convertMaps(
      (streamer['giftersHistory'] as List<dynamic>?) ??
          <dynamic>[],
    );

    history.insert(0, <String, dynamic>{
      'userId': senderId,
      'name': currentUser['name']?.toString() ?? 'User',
      'coins': giftCoins,
      'period': 'DAILY',
      'createdAt': DateTime.now().toIso8601String(),
      'mode': 'TEST',
    });

    streamer['giftersHistory'] = history;

    final Map<String, dynamic> crownInfo =
        resolveStreamerCrownOrDemon(received + giftCoins);

    final Map<String, dynamic> banner = <String, dynamic>{
      'senderName': currentUser['name'],
      'senderLevel': currentUser['level'],
      'giftName': giftName,
      'streamerName': streamer['name'],
      'streamerCrown': crownInfo['title'],
      'crownColor': crownInfo['color'],
      'mode': 'TEST',
    };

    if (activeGlobalGiftBanner == null) {
      activeGlobalGiftBanner = banner;
    } else {
      _giftTickerQueue.add(banner);
    }

    notifyListeners();
    return true;
  }

  // Test Coins are explicitly marked test credits, never real currency.
  bool addTestCoins(int amount) {
    if (!isTestMode || amount <= 0) return false;

    final int currentCoins =
        (currentUser['coins'] as num?)?.toInt() ?? 0;
    currentUser['coins'] = currentCoins + amount;
    notifyListeners();
    return true;
  }

  bool canStartLive() {
    // Only the trusted Owner or a server-approved Host may publish.
    // User level and public ZOONL ID never grant broadcast permission.
    return isOwner || currentUser['isVerifiedStreamer'] == true;
  }

  void toggleLiveStatus({
    required bool goLive,
    String mode = 'VIDEO',
  }) {
    if (goLive && !canStartLive()) return;

    final String safeMode =
        mode.toUpperCase() == 'AUDIO' ? 'AUDIO' : 'VIDEO';

    currentUser['isLive'] = goLive;
    currentUser['liveMode'] = safeMode;
    currentUser['offlineSince'] =
        goLive ? null : DateTime.now();

    notifyListeners();
  }

  void moderateUser({
    required Map<String, dynamic> streamer,
    required String targetUserId,
    required String action,
    required bool actorIsStreamer,
    required bool actorIsAdmin,
    required String actorVipTier,
  }) {
    if (targetUserId.trim().isEmpty ||
        targetUserId == streamer['userId']?.toString()) {
      return;
    }

    final bool owner = isOwner;
    final bool streamerOwner =
        currentUser['id']?.toString() ==
            streamer['userId']?.toString();

    final List<dynamic> admins =
        streamer['roomAdmins'] as List<dynamic>? ?? <dynamic>[];

    final bool verifiedRoomAdmin = admins
        .map((dynamic id) => id.toString())
        .contains(currentUser['id']?.toString());

    final bool canActAsStreamer = owner || streamerOwner;
    final bool canActAsAdmin =
        !canActAsStreamer && verifiedRoomAdmin && actorIsAdmin;

    final List<String> muted = List<String>.from(
      (streamer['mutedUsers'] as List<dynamic>?) ?? <dynamic>[],
    );
    final List<String> blacklist = List<String>.from(
      (streamer['blacklist'] as List<dynamic>?) ?? <dynamic>[],
    );
    final List<String> booted = List<String>.from(
      (streamer['bootedUsers'] as List<dynamic>?) ?? <dynamic>[],
    );

    if (canActAsStreamer) {
      switch (action) {
        case 'MUTE':
          if (!muted.contains(targetUserId)) muted.add(targetUserId);
          break;
        case 'UNMUTE':
          muted.remove(targetUserId);
          break;
        case 'BLACKLIST':
          if (!blacklist.contains(targetUserId)) {
            blacklist.add(targetUserId);
          }
          break;
        case 'BOOT':
          if (!booted.contains(targetUserId)) {
            booted.add(targetUserId);
          }
          break;
      }
    } else if (canActAsAdmin) {
      final bool hasVip =
          actorVipTier == 'VIP' || actorVipTier == 'SVIP';
      if (hasVip &&
          action == 'MUTE' &&
          !muted.contains(targetUserId)) {
        muted.add(targetUserId);
      } else if (hasVip && action == 'UNMUTE') {
        muted.remove(targetUserId);
      }
    }

    streamer['mutedUsers'] = muted;
    streamer['blacklist'] = blacklist;
    streamer['bootedUsers'] = booted;
    notifyListeners();
  }

  @override
  void dispose() {
    _tickerTimer?.cancel();
    _tickerTimer = null;
    super.dispose();
  }
}

class ZoonlMainShell extends StatefulWidget {
  const ZoonlMainShell({super.key});

  @override
  State<ZoonlMainShell> createState() => _ZoonlMainShellState();
}

class _ZoonlMainShellState extends State<ZoonlMainShell> with WidgetsBindingObserver {
  final ZoonlStore store = ZoonlStore.instance;
  Timer? _presenceTimer;
  bool _restrictionLoading = true;
  bool _accountRestricted = false;
  String? _restrictionReason;

  int topTabIndex = 0;
  int bottomIndex = 0;
  String _localTestPage = 'home';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.checkTrialExpiryAndMoveToBackup();
    store.addListener(_onStoreChanged);
    _startPresenceHeartbeat();
    _touchPresence();
    _checkAccountRestriction();
  }

  Future<void> _checkAccountRestriction() async {
    final uid = Backend.currentUserId;
    if (uid == null) {
      if (mounted) setState(() => _restrictionLoading = false);
      return;
    }
    try {
      final row = await Backend.client
          .from('zoonl_user_restrictions')
          .select('is_active,reason')
          .eq('user_id', uid)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _accountRestricted = row?['is_active'] == true;
        _restrictionReason = row?['reason']?.toString();
        _restrictionLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _restrictionLoading = false);
    }
  }

  void _startPresenceHeartbeat() {
    _presenceTimer?.cancel();
    _presenceTimer = Timer.periodic(const Duration(seconds: 45), (_) => _touchPresence());
  }

  Future<void> _touchPresence() async {
    if (Backend.currentUserId == null) return;
    try {
      await Backend.client.rpc('touch_zoonl_presence');
    } catch (_) {
      // Presence is optional and must never block the live app.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPresenceHeartbeat();
      _touchPresence();
      _checkAccountRestriction();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _presenceTimer?.cancel();
      _presenceTimer = null;
    }
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_onStoreChanged);
    super.dispose();
  }

  Future<void> _handleSystemBack() async {
    // Back inside Short Video must never expose the authentication/email page.
    // First return to the app's For You surface; a second back asks whether
    // the user really wants to leave the app. Logout remains a separate action.
    if (bottomIndex != 0 || topTabIndex != 0) {
      if (!mounted) return;
      setState(() {
        bottomIndex = 0;
        topTabIndex = 0;
      });
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Exit ZOONL LIVE?'),
        content: const Text('Do you want to leave the app? You will remain signed in.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('STAY'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('EXIT APP'),
          ),
        ],
      ),
    );
    if (leave == true) await SystemNavigator.pop();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_restrictionLoading && Backend.currentUserId != null) {
      return const Scaffold(
        backgroundColor: Color(0xFFFFF7FC),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_accountRestricted) {
      return Scaffold(
        backgroundColor: const Color(0xFFFFF7FC),
        appBar: AppBar(title: const Text('ZOONL LIVE Account Status')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline_rounded, size: 54, color: Color(0xFF7652A1)),
                const SizedBox(height: 14),
                const Text(
                  'ACCOUNT PERMANENTLY RESTRICTED',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                ),
                const SizedBox(height: 8),
                Text(
                  (_restrictionReason ?? '').trim().isEmpty
                      ? 'Your account access has been restricted by ZOONL LIVE moderation.'
                      : 'Reason: $_restrictionReason',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Text(
                  'If you believe this is an error, contact official ZOONL LIVE support.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }
    final Map<String, dynamic>? welcome = store.pendingNewIdWelcome;
    final isShortVideoFullScreen = bottomIndex == 0 && topTabIndex == 1;
    final completeBody = ZoonlCompleteBody(
      topTabIndex: topTabIndex,
      bottomIndex: bottomIndex,
      localTestPage: _localTestPage,
      onLocalTestPageChanged: (page) => setState(() => _localTestPage = page),
      onSwitchToLive: () {
        setState(() {
          bottomIndex = 0;
          topTabIndex = 2;
        });
      },
      onExitShortVideo: () {
        setState(() {
          bottomIndex = 0;
          topTabIndex = 0;
        });
      },
    );

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_handleSystemBack());
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFFFF7FC),
      body: Stack(
        children: <Widget>[
          if (isShortVideoFullScreen)
            Positioned.fill(child: completeBody)
          else
            SafeArea(
              child: Column(
                children: <Widget>[
                  _buildModeBanner(),
                  if (store.activeGlobalGiftBanner != null)
                    _buildGlobalGiftBanner(store.activeGlobalGiftBanner!),
                  if (bottomIndex == 0 && topTabIndex != 1) _buildTopActionBar(),
                  if (bottomIndex == 0 && topTabIndex != 1) _buildTopSectionTabs(),
                  Expanded(child: completeBody),
                ],
              ),
            ),
          if (welcome != null) _buildNewIdWelcomeOverlay(welcome),
        ],
      ),
      bottomNavigationBar: isShortVideoFullScreen ? null : _buildBottomBar(),
      ),
    );
  }

  Widget _buildModeBanner() => const SizedBox.shrink();

  Widget _buildGlobalGiftBanner(Map<String, dynamic> banner) {
    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 4,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[
            Color(0xFF263746),
            Color(0xFFF7F2FF),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF8B5CF6),
        ),
      ),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.card_giftcard,
            color: Color(0xFFFFD700),
            size: 16,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${banner['senderName']} → ${banner['giftName']} → '
              '${banner['streamerName']} [${banner['streamerCrown']}]',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (banner['mode'] == 'TEST')
            const Text(
              'LIVE EVENT',
              style: TextStyle(
                color: Color(0xFF8B5CF6),
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTopActionBar() {
    Widget actionButton({required String tooltip, required IconData icon, required VoidCallback onTap, String? imageFile}) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            width: 38,
            height: 34,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFDFBFF), Color(0xFFE8DDF8)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFD7C5F0)),
              boxShadow: const [BoxShadow(color: Color(0x22765BB2), blurRadius: 7, offset: Offset(0, 2))],
            ),
            child: imageFile == null
                ? Icon(icon, size: 19, color: const Color(0xFF684B91))
                : _navArtwork(imageFile, icon, size: 25),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 3, 12, 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          actionButton(
            tooltip: 'Search users',
            icon: Icons.search_rounded,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const UserSearchScreen()),
            ),
          ),
          if (bottomIndex == 0 && topTabIndex == 0)
            actionButton(
              tooltip: 'Create Short',
              icon: Icons.add_rounded,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ShortVideoScreen(startInStudio: true),
                ),
              ),
            ),
          actionButton(
            tooltip: 'Settings',
            icon: Icons.settings_rounded,
            imageFile: '1796822857433.png',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsCenterScreen()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopSectionTabs() {
    const List<Map<String, String>> sections = <Map<String, String>>[
      <String, String>{'label': 'For You', 'image': '1797492670489.png'},
      <String, String>{'label': 'Following', 'image': '1797492650608.png'},
      <String, String>{'label': 'Live', 'image': '1796890838897.png'},
      <String, String>{'label': 'PK', 'image': '1796822922687.png'},
      <String, String>{'label': 'Audio', 'image': '1796822822924.png'},
    ];

    return Container(
      height: 80,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF4EAFB), Color(0xFFE5F5F6), Color(0xFFF8EAF1)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: const Color(0xFFD6C6E8), width: 1.1),
        boxShadow: const [
          BoxShadow(color: Color(0x332D1B49), blurRadius: 15, offset: Offset(0, 5)),
          BoxShadow(color: Color(0x88FFFFFF), blurRadius: 5, offset: Offset(0, -2)),
        ],
      ),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
        scrollDirection: Axis.horizontal,
        itemCount: 6,
        separatorBuilder: (_, __) => const SizedBox(width: 5),
        itemBuilder: (BuildContext context, int index) {
          final bool active = topTabIndex == index;
          if (index == 5) {
            return InkWell(
              onTap: () => setState(() => topTabIndex = 5),
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 64,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFFF0B8), Color(0xFFD79A35), Color(0xFF6F4315)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: const Color(0xFFFFE7A0), width: 1.2),
                        boxShadow: const [
                          BoxShadow(color: Color(0x66D79A35), blurRadius: 9, offset: Offset(0, 3)),
                        ],
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.diamond_rounded, size: 21, color: Color(0xFF57340F)),
                          Text('VVIP', style: TextStyle(
                            color: Color(0xFF57340F), fontSize: 9, height: 1,
                            fontWeight: FontWeight.w900, letterSpacing: .8,
                          )),
                        ],
                      ),
                    ),
                    Text(
                      'VIP Hub',
                      maxLines: 1,
                      style: TextStyle(
                        color: active
                            ? const Color(0xFF68458C)
                            : const Color(0xFF594C70),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (active)
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        width: 25,
                        height: 2,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFD36E),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ),
            );
          }

          final section = sections[index];
          return InkWell(
            onTap: () => setState(() => topTabIndex = index),
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 64,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  SizedBox(
                    width: 49,
                    height: 49,
                    child: Image.network(
                      '$_cosmetics3dBase${section['image']}',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.image_not_supported_outlined,
                        color: Colors.white54,
                        size: 30,
                      ),
                    ),
                  ),
                  Text(
                    section['label']!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: active
                          ? const Color(0xFF68458C)
                          : const Color(0xFF594C70),
                      fontSize: 10,
                      fontWeight: active ? FontWeight.w900 : FontWeight.w600,
                    ),
                  ),
                  if (active)
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      width: 25,
                      height: 2,
                      decoration: BoxDecoration(
                        color: const Color(0xFF72BFC0),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildNewIdWelcomeOverlay(
    Map<String, dynamic> welcome,
  ) {
    return Container(
      color: Color(0x667B68A0),
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFF8B5CF6),
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.auto_awesome,
                color: Color(0xFF8B5CF6),
                size: 42,
              ),
              const SizedBox(height: 10),
              Text(
                welcome['title']?.toString() ??
                    'Welcome to ZOONL LIVE',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF8B5CF6),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                welcome['subtitle']?.toString() ?? '',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF35C6D0),
                ),
                onPressed: () {
                  store.pendingNewIdWelcome = null;
                  store.refresh();
                },
                child: const Text(
                  'Continue',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const String _cosmetics3dBase = 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/';

  Widget _navArtwork(String file, IconData fallback, {double size = 28}) {
    return Image.network(
      '$_cosmetics3dBase$file',
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => Icon(fallback, size: size),
    );
  }

  Widget _buildNavItem({
    required String label,
    required String file,
    required IconData fallback,
    required int index,
    required bool selected,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () => setState(() {
          bottomIndex = index;
          if (index == 0) topTabIndex = 0;
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 1),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 44,
                height: 41,
                padding: const EdgeInsets.all(1),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: selected
                        ? const [Color(0xFFFFE5A3), Color(0xFFB98BFF), Color(0xFF65DCE2)]
                        : const [Color(0x88FFFFFF), Color(0x55C9B8E8)],
                  ),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: selected ? const Color(0xFFFFD98B) : const Color(0x66FFFFFF),
                    width: selected ? 1.2 : .6,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: selected ? const Color(0x668B5CF6) : const Color(0x22765BB2),
                      blurRadius: selected ? 12 : 7,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Center(child: _navArtwork(file, fallback, size: 36)),
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: 11,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: selected ? const Color(0xFF55377B) : const Color(0xFF625778),
                        fontSize: 8.5,
                        height: 1.1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: .15,
                        shadows: const [Shadow(color: Color(0x66FFFFFF), blurRadius: 3, offset: Offset(0, 1))],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomDesignItem({
    required String imageName,
    required String label,
    required int destination,
    required IconData fallbackIcon,
    VoidCallback? onTap,
    bool? selectedOverride,
  }) {
    final bool selected = selectedOverride ?? bottomIndex == destination;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap ?? () => setState(() => bottomIndex = destination),
        child: Container(
          height: 61,
          margin: const EdgeInsets.symmetric(horizontal: 0.5, vertical: 3),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: selected
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[Color(0xFFEBDDF7), Color(0xFFD8EAF0)],
                  )
                : null,
            border: selected
                ? Border.all(color: const Color(0xFFE8D49A), width: 0.8)
                : null,
            boxShadow: selected
                ? const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x557D64A8),
                      blurRadius: 7,
                      offset: Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Image.network(
                '$_cosmetics3dBase$imageName',
                width: 30,
                height: 30,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Icon(
                  fallbackIcon,
                  size: 22,
                  color: selected
                      ? const Color(0xFF55377B)
                      : const Color(0xFF526477),
                ),
              ),
              const SizedBox(height: 1),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.0,
                  height: 1.05,
                  foreground: Paint()..shader = const LinearGradient(
                    colors: <Color>[
                      Color(0xFF563A80),
                      Color(0xFF287C83),
                    ],
                  ).createShader(const Rect.fromLTWH(0, 0, 70, 14)),
                  fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return BottomAppBar(
      color: Colors.transparent,
      elevation: 12,
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: 78,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: <Widget>[
            Container(
              height: 68,
              margin: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0xFFF5EAF8),
                    Color(0xFFE5F0F5),
                    Color(0xFFE8E4F3),
                  ],
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(25),
                ),
                border: const Border(
                  top: BorderSide(color: Color(0xFFB7D1D9), width: 1.2),
                ),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x332D1B49),
                    blurRadius: 15,
                    offset: Offset(0, -4),
                  ),
                  BoxShadow(
                    color: Color(0x66FFFFFF),
                    blurRadius: 12,
                    spreadRadius: -2,
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  _bottomDesignItem(
                    imageName: '1796823230748.png',
                    label: 'Home',
                    destination: 0,
                    fallbackIcon: Icons.home_filled,
                    selectedOverride: bottomIndex == 0 && topTabIndex == 0,
                    onTap: () => setState(() {
                      bottomIndex = 0;
                      topTabIndex = 0;
                      _localTestPage = 'home';
                    }),
                  ),
                  _bottomDesignItem(
                    imageName: '1796822898850.png',
                    label: 'Short Video',
                    destination: 0,
                    fallbackIcon: Icons.video_library_rounded,
                    selectedOverride: bottomIndex == 0 && topTabIndex == 1,
                    onTap: () => setState(() {
                      bottomIndex = 0;
                      topTabIndex = 1;
                      _localTestPage = 'shorts';
                    }),
                  ),
                  _centerLiveItem(),
                  _bottomDesignItem(
                    imageName: '1796823194239.png',
                    label: 'Message',
                    destination: 1,
                    fallbackIcon: Icons.mail_outline,
                  ),

                  _bottomDesignItem(
                    imageName: '1796823275709.png',
                    label: 'Support',
                    destination: 3,
                    fallbackIcon: Icons.support_agent,
                  ),
                  _bottomDesignItem(
                    imageName: '1796823134222.png',
                    label: 'Wallet',
                    destination: 2,
                    fallbackIcon: Icons.account_balance_wallet_outlined,
                  ),
                  _bottomDesignItem(
                    imageName: '1796823307867.png',
                    label: 'Profile',
                    destination: 4,
                    fallbackIcon: Icons.person_outline,
                  ),
                ],
              ),
            ),

          ],
        ),
      ),
    );
  }

  Widget _centerLiveItem() {
    return Expanded(
      child: InkWell(
        onTap: _openCenterLiveStartSheet,
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          height: 66,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 49,
                height: 49,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFFE8A8), Color(0xFF55D7C7), Color(0xFF7650B6)],
                  ),
                  border: Border.all(color: const Color(0xFFFFF2C7), width: 1.4),
                  boxShadow: const [
                    BoxShadow(color: Color(0xAA28163D), blurRadius: 9, offset: Offset(0, 3)),
                    BoxShadow(color: Color(0x8875E9D8), blurRadius: 8, spreadRadius: 1),
                  ],
                ),
                child: ClipOval(
                  child: Image.network(
                    'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_tab_live.jpeg.png',
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(Icons.videocam_rounded, color: Colors.white, size: 28),
                  ),
                ),
              ),
              const Text('LIVE', style: TextStyle(
                color: Color(0xFFFFE7A4), fontSize: 8, fontWeight: FontWeight.w900,
                letterSpacing: .7, shadows: [Shadow(color: Colors.black, blurRadius: 4)],
              )),
            ],
          ),
        ),
      ),
    );
  }

  void _openCenterLiveStartSheet() {
    if (store.isTestMode) {
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: const Color(0xFF21162F),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
        builder: (sheetContext) => SafeArea(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(padding: EdgeInsets.all(16), child: Text('LOCAL LIVE PREVIEW', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
            ListTile(
              leading: const Icon(Icons.videocam_rounded, color: Color(0xFFFFD98B)),
              title: const Text('Video Live Preview', style: TextStyle(color: Colors.white)),
              onTap: () { Navigator.pop(sheetContext); setState(() { bottomIndex = 0; topTabIndex = 2; }); },
            ),
            ListTile(
              leading: const Icon(Icons.graphic_eq_rounded, color: Color(0xFF55D7C7)),
              title: const Text('Audio Room Preview', style: TextStyle(color: Colors.white)),
              onTap: () { Navigator.pop(sheetContext); setState(() { bottomIndex = 0; topTabIndex = 4; }); },
            ),
          ],
        )),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF302044),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('START BROADCAST',
                style: TextStyle(color: Color(0xFFFFD98B), fontWeight: FontWeight.w900, fontSize: 16)),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.videocam_rounded, color: Color(0xFFFFD98B), size: 30),
                title: const Text('Video Live', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                subtitle: const Text('Start your live camera broadcast', style: TextStyle(color: Colors.white60, fontSize: 11)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (!store.canStartLive()) {
                    _showMessage('Live शुरू करने के लिए Owner या approved Host status जरूरी है।');
                    return;
                  }
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => LiveScreen(
                      userName: store.currentUser['name']?.toString() ?? 'ZOONL User',
                      userId: store.currentUser['id']?.toString() ?? '',
                    ),
                  ));
                },
              ),
              ListTile(
                leading: const Icon(Icons.graphic_eq_rounded, color: Color(0xFF55D7C7), size: 30),
                title: const Text('Audio Room', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                subtitle: const Text('Start an audio broadcast with seats', style: TextStyle(color: Colors.white60, fontSize: 11)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (!store.canStartLive()) {
                    _showMessage('Audio Room शुरू करने के लिए Owner या approved Host status जरूरी है।');
                    return;
                  }
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => LiveScreen(
                      userName: store.currentUser['name']?.toString() ?? 'ZOONL User',
                      userId: store.currentUser['id']?.toString() ?? '',
                      roomType: 'audio',
                    ),
                  ));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

class ZoonlCompleteBody extends StatefulWidget {
  final int topTabIndex;
  final int bottomIndex;
  final String localTestPage;
  final ValueChanged<String> onLocalTestPageChanged;
  final VoidCallback onSwitchToLive;
  final VoidCallback onExitShortVideo;

  const ZoonlCompleteBody({
    super.key,
    required this.topTabIndex,
    required this.bottomIndex,
    required this.localTestPage,
    required this.onLocalTestPageChanged,
    required this.onSwitchToLive,
    required this.onExitShortVideo,
  });

  @override
  State<ZoonlCompleteBody> createState() =>
      _ZoonlCompleteBodyState();
}

class _ZoonlCompleteBodyState extends State<ZoonlCompleteBody> {
  final ZoonlStore store = ZoonlStore.instance;

  String selectedVideoFilter = 'VIP Velvet Glow';
  bool recordingShort = false;
  int _activePkFeedIndex = 0;
  Future<List<Map<String, dynamic>>>? _pkBattlesFuture;

  final TextEditingController shortCaptionCtrl =
      TextEditingController();

  double skinSmooth = 0.75;
  double faceSize = 0.50;
  double eyeSize = 0.65;

  String eyeLens = 'Crystal Hazel';
  String eyeColor = 'Amber Gold';
  String makeupPreset = 'Royal Glamour';

  bool micMuted = false;
  bool camMuted = false;

  String pkModeSelected = '6P';
  String historyPeriod = 'DAILY';

  String kycCountry = 'Pakistan';
  String kycDob = '';

  bool kycFrontUploaded = false;
  bool kycBackUploaded = false;
  bool kycCardSelfieUploaded = false;

  final TextEditingController payoutAccountCtrl =
      TextEditingController();

  final TextEditingController agencyTrackCtrl =
      TextEditingController();

  bool registrationSubmitted = false;


  @override
  void dispose() {
    shortCaptionCtrl.dispose();
    payoutAccountCtrl.dispose();
    agencyTrackCtrl.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Map<String, dynamic>? _findStreamer(String mode) {
    for (final Map<String, dynamic> streamer in store.streamers) {
      if (streamer['mode'] == mode) return streamer;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (store.isTestMode) return _buildLocalTestScreen();
    if (widget.bottomIndex == 1) return _buildInboxScreen();
    if (widget.bottomIndex == 2) {
      return _buildWalletAndEarningScreen();
    }
    if (widget.bottomIndex == 3) return _buildSupportAiScreen();
    if (widget.bottomIndex == 4) {
      return _buildProfileAndSettingsScreen();
    }

    switch (widget.topTabIndex) {
      case 0:
        return const ShortVideoScreen();
      case 1:
        return ShortVideoScreen(followingOnly: true, onExitFullScreen: widget.onExitShortVideo);
      case 2:
        return const ShortVideoScreen(liveOnly: true);
      case 3:
        return _buildPkSection();
      case 4:
        return _buildAudioSection();
      default:
        return _buildVipHubSection();
    }
  }


  Widget _buildLocalTestScreen() {
    final page = widget.bottomIndex == 4
        ? 'profile'
        : widget.bottomIndex == 1
            ? 'messages'
            : widget.bottomIndex == 2
                ? 'wallet'
                : widget.bottomIndex == 3
                    ? 'support'
                    : widget.topTabIndex == 5
                        ? 'prime'
                        : widget.topTabIndex == 2
                            ? 'live'
                            : widget.topTabIndex == 4
                                ? 'audio'
                                : widget.topTabIndex == 3
                                    ? 'pk'
                                    : widget.topTabIndex == 1
                                        ? 'shorts'
                                        : widget.localTestPage;
    final title = switch (page) {
      'profile' => 'MY PROFILE PREVIEW',
      'prime' => 'PRIME & VIP MEMBERSHIPS',
      'live' => 'VIDEO LIVE TEST PREVIEW',
      'audio' => 'AUDIO ROOM TEST PREVIEW',
      'shorts' => 'SHORT VIDEO TEST PREVIEW',
      'gifts' => 'GIFTS & ANIMATIONS',
      'wallet' => 'WALLET TEST PREVIEW',
      'messages' => 'MESSAGES TEST PREVIEW',
      'support' => 'ZOONL SUPPORT PREVIEW',
      _ => 'ZOONL TEST HOME',
    };
    Widget action(String label, IconData icon, String destination, {String? subtitle}) {
      return Card(
        elevation: 1,
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFE5D9F0))),
        child: ListTile(
          leading: CircleAvatar(backgroundColor: const Color(0xFFEDE3F8), child: Icon(icon, color: const Color(0xFF70469A))),
          title: Text(label, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF39264C))),
          subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 11, color: Color(0xFF82758D))),
          trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF80669A)),
          onTap: () => widget.onLocalTestPageChanged(destination),
        ),
      );
    }
    Widget info(String heading, String detail, IconData icon) => Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE5D9F0))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: const Color(0xFF70469A), size: 27),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(heading, style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF39264C))),
          const SizedBox(height: 5),
          Text(detail, style: const TextStyle(fontSize: 12, height: 1.4, color: Color(0xFF71647D))),
        ])),
      ]),
    );
    return Scaffold(
      backgroundColor: const Color(0xFFFFF7FC),
      body: SafeArea(child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 28),
        children: [
          Row(children: [
            if (page != 'home') IconButton(onPressed: () => widget.onLocalTestPageChanged('home'), icon: const Icon(Icons.arrow_back_rounded)),
            const Expanded(child: Text('ZOONL LIVE • LOCAL TEST MODE', style: TextStyle(color: Color(0xFF7955A0), fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: .6))),
            const Icon(Icons.science_outlined, color: Color(0xFF7955A0)),
          ]),
          const SizedBox(height: 8),
          Text(title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: Color(0xFF38254C))),
          const SizedBox(height: 12),
          if (page == 'home') ...[
            info('Test account: ZOONL TEST USER', 'Local demo profile only. No real account, server balance, purchases or broadcasts.', Icons.account_circle_rounded),
            const SizedBox(height: 12),
            action('My Profile', Icons.person_rounded, 'profile', subtitle: 'Profile card, public identity and profile controls'),
            action('Prime / VIP / SVIP / VVIP', Icons.workspace_premium_rounded, 'prime', subtitle: 'Membership tiers and preview cards'),
            action('Video Live', Icons.videocam_rounded, 'live', subtitle: 'Open local host-room preview'),
            action('Audio Room', Icons.graphic_eq_rounded, 'audio', subtitle: 'Open local audio-seat preview'),
            action('Short Video', Icons.video_library_rounded, 'shorts', subtitle: 'Recording and feed UI preview'),
            action('Gifts & SVGA Animations', Icons.card_giftcard_rounded, 'gifts', subtitle: 'Open the supplied SVGA test lab'),
            action('Wallet & Top-up', Icons.account_balance_wallet_rounded, 'wallet', subtitle: 'Demo balances only, no payment flow'),
            action('Messages', Icons.chat_rounded, 'messages'),
            action('Support', Icons.support_agent_rounded, 'support'),
          ] else if (page == 'profile') ...[
            info('ZOONL TEST USER', 'Test ID: TEST-USER-001\nCountry: United Arab Emirates\nAccount type: Local Preview\nVerification: Demo only', Icons.account_circle_rounded),
            const SizedBox(height: 12),
            info('Profile levels', 'Wealth Level: 4\nTalent Level: Preview\nProfile frame: Preview only', Icons.stars_rounded),
            action('Prime / VIP Memberships', Icons.workspace_premium_rounded, 'prime'),
            action('Edit Profile Preview', Icons.edit_rounded, 'profile-edit'),
          ] else if (page == 'prime') ...[
            info('PRIME', 'Membership landing page preview. No purchase or activation is performed in Test Mode.', Icons.workspace_premium_rounded),
            for (final tier in ['VIP', 'SVIP', 'VVIP']) info(tier, 'Preview membership card • status is not activated • no payment available', Icons.diamond_rounded),
          ] else if (page == 'live' || page == 'audio') ...[
            info(page == 'live' ? 'VIDEO LIVE ROOM' : 'AUDIO ROOM', 'Local UI preview only. Camera, microphone publishing, room creation and other viewers are not connected in this mode.', page == 'live' ? Icons.videocam_rounded : Icons.graphic_eq_rounded),
            info('Host seat', 'ZOONL TEST USER • Seat 1', Icons.person_pin_circle_rounded),
            info('Room controls preview', 'Mute • Camera • Invite • Gifts • Close room', Icons.tune_rounded),
            if (page == 'audio') info('Room seats', 'Seat 1: Host\nSeat 2–5: Available preview seats', Icons.event_seat_rounded),
          ] else if (page == 'pk') ...[
            info('PK BATTLE PREVIEW', 'PK layout preview only. Matchmaking, opponent discovery, scoring sync and rewards are not connected in local Test Mode.', Icons.sports_kabaddi_rounded),
          ] else if (page == 'shorts') ...[
            info('SHORT VIDEO', 'Feed and recording screens currently require authenticated storage and publishing services. This local panel confirms navigation only; it does not publish or upload.', Icons.video_library_rounded),
            action('Open Short Video Studio', Icons.movie_creation_rounded, 'studio'),
          ] else if (page == 'gifts') ...[
            info('SVGA TEST LAB', 'Choose the ZIP supplied for the three animation assets. This is a local preview.', Icons.animation_rounded),
            FilledButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ZoonlSvgaTestLabScreen())), icon: const Icon(Icons.play_circle_outline), label: const Text('OPEN SVGA ANIMATION TEST LAB')),
          ] else if (page == 'wallet') ...[
            info('DEMO WALLET', 'Coins: 50,000 (demo)\nDiamonds: 1,000 (demo)\nReal balance: Not connected', Icons.account_balance_wallet_rounded),
            info('Payments disabled', 'Top-up, withdrawal and transaction records need the live backend and are intentionally disabled in this preview.', Icons.lock_outline_rounded),
          ] else if (page == 'messages') ...[
            info('MESSAGES', 'Inbox needs a real account and messaging backend. The local preview does not create or send messages.', Icons.chat_rounded),
          ] else if (page == 'support') ...[
            info('ZOONL SUPPORT', 'Support screen navigation preview. AI support and connected account history are not available offline.', Icons.support_agent_rounded),
          ] else ...[
            info('PROFILE EDIT PREVIEW', 'Local-only preview. Changes are not saved to a real account.', Icons.edit_rounded),
            action('Back to Profile', Icons.person_rounded, 'profile'),
          ],
          const SizedBox(height: 12),
          if (page != 'home') OutlinedButton.icon(onPressed: () => widget.onLocalTestPageChanged('home'), icon: const Icon(Icons.home_rounded), label: const Text('BACK TO TEST HOME')),
        ],
      )),
    );
  }

  Widget _buildShortVideoSection() => const ShortVideoScreen();

  Future<List<Map<String, dynamic>>> _loadActiveRooms(String roomType) async {
    final cutoff = DateTime.now().toUtc()
        .subtract(const Duration(seconds: 90)).toIso8601String();
    final sessions = await Backend.client
        .from('room_live_sessions')
        .select('room_id')
        .eq('session_status', 'live')
        .gte('last_heartbeat_at', cutoff);
    final ids = (sessions as List)
        .map((row) => (row as Map)['room_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return <Map<String, dynamic>>[];
    final rows = await Backend.client
        .from('live_rooms')
        .select('id,owner_id,room_name,room_type,viewer_count,is_private,is_locked,poster_url')
        .eq('is_live', true)
        .eq('room_type', roomType)
        .eq('is_private', false)
        .eq('is_locked', false)
        .inFilter('id', ids)
        .order('created_at', ascending: false)
        .limit(30);
    return (rows as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Widget _activeRoomList(String roomType) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _loadActiveRooms(roomType),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _emptyState('Live rooms unavailable', 'Please refresh and try again.');
        }
        final rooms = snapshot.data ?? <Map<String, dynamic>>[];
        if (rooms.isEmpty) {
          return _emptyState(
            roomType == 'audio' ? 'No active audio rooms' : 'No one is live right now',
            'Only currently active rooms appear here.',
          );
        }
        return ListView(
          padding: const EdgeInsets.all(12),
          children: rooms.map((room) {
            final roomId = room['id'].toString();
            final title = (room['room_name'] ?? 'ZOONL LIVE').toString();
            final count = (room['viewer_count'] as num?)?.toInt() ?? 0;
            return InkWell(
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => LiveScreen(
                    userName: (store.currentUser['name'] ?? 'ZOONL User').toString(),
                    userId: (store.currentUser['id'] ?? '').toString(),
                    joinRoomId: roomId,
                    roomType: roomType,
                  ),
                ),
              ),
              borderRadius: BorderRadius.circular(16),
              child: _luxuryCard(
                title: title,
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: SizedBox(
                        width: 66,
                        height: 66,
                        child: (room['poster_url'] ?? '').toString().startsWith('http')
                            ? Image.network(
                                room['poster_url'].toString(),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(colors: [Color(0xFFDCCBFA), Color(0xFFC6EBF5)]),
                                  ),
                                  child: Icon(roomType == 'audio' ? Icons.headphones_rounded : Icons.videocam_rounded,
                                      color: const Color(0xFF72519B), size: 30),
                                ),
                              )
                            : Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(colors: [Color(0xFFDCCBFA), Color(0xFFC6EBF5)]),
                                ),
                                child: Icon(roomType == 'audio' ? Icons.headphones_rounded : Icons.videocam_rounded,
                                    color: const Color(0xFF72519B), size: 30),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text('$count viewers', style: const TextStyle(fontWeight: FontWeight.w700))),
                    const Icon(Icons.circle, color: Colors.redAccent, size: 9),
                    const SizedBox(width: 5),
                    const Text('LIVE', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildLiveSection() => _activeRoomList('video');

  Future<List<Map<String, dynamic>>> _loadActivePkBattles() async {
    // Home PK is a live feed, not match history or an invitation queue.
    final rows = await Backend.client
        .from('pk_battles')
        .select('id,battle_type,battle_status,duration_minutes,max_participants,started_at')
        .inFilter('battle_status', <String>['active', 'live', 'started'])
        .not('started_at', 'is', null)
        .order('started_at', ascending: false)
        .limit(20);
    final battles = <Map<String, dynamic>>[];
    for (final raw in rows as List) {
      final battle = Map<String, dynamic>.from(raw as Map);
      final battleId = (battle['id'] as num?)?.toInt();
      if (battleId == null) continue;
      final participantRows = await Backend.client
          .from('pk_participants')
          .select('user_id,team_number,score')
          .eq('battle_id', battleId)
          .order('team_number')
          .order('joined_at');
      final participants = (participantRows as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      if (participants.length < 2) continue;
      final userIds = participants
          .map((row) => (row['user_id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();
      if (userIds.length < 2) continue;
      final profileRows = await Backend.client
          .from('user_public_profiles')
          .select('user_id,display_name,username,avatar_url,zoonl_id')
          .inFilter('user_id', userIds);
      final profiles = <String, Map<String, dynamic>>{
        for (final row in profileRows as List)
          (row['user_id'] ?? '').toString(): Map<String, dynamic>.from(row as Map),
      };
      final roomRows = await Backend.client
          .from('live_rooms')
          .select('id,owner_id,room_name,viewer_count')
          .inFilter('owner_id', userIds)
          .eq('is_live', true)
          .eq('room_type', 'video')
          .eq('is_private', false)
          .eq('is_locked', false)
          .order('created_at', ascending: false);
      final rooms = (roomRows as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      if (rooms.isEmpty) continue;
      battle['participants'] = participants;
      battle['profiles'] = profiles;
      battle['live_rooms'] = rooms;
      battles.add(battle);
    }
    return battles;
  }

  Future<void> _openPkLiveRoom(Map<String, dynamic> battle) async {
    final rooms = (battle['live_rooms'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (rooms.isEmpty || !mounted) return;
    final room = rooms.first;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (store.currentUser['name'] ?? 'ZOONL User').toString(),
          userId: (store.currentUser['id'] ?? '').toString(),
          joinRoomId: room['id'].toString(),
          roomType: 'video',
          initialPkBattleId: (battle['id'] as num).toInt(),
        ),
      ),
    );
  }

  Widget _buildPkSection() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _pkBattlesFuture ??= _loadActivePkBattles(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _emptyState(
            'PK status unavailable',
            'Active PK battles could not be checked. Please refresh.',
          );
        }
        final battles = snapshot.data ?? <Map<String, dynamic>>[];
        if (battles.isEmpty) {
          return _emptyState(
            'No active PK battle',
            'Only started matches with live participants appear here. Waiting rooms and old matches stay hidden.',
          );
        }
        return RefreshIndicator(
          onRefresh: () async {
            final next = _loadActivePkBattles();
            if (mounted) setState(() => _pkBattlesFuture = next);
            await next;
          },
          child: PageView.builder(
            scrollDirection: Axis.vertical,
            itemCount: battles.length,
            onPageChanged: (index) => setState(() => _activePkFeedIndex = index),
            itemBuilder: (context, index) {
              final battle = battles[index];
              final type = (battle['battle_type'] ?? 'PK').toString();
              final duration = (battle['duration_minutes'] as num?)?.toInt() ?? 0;
              final participants = (battle['participants'] as List? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .toList();
              final profiles = (battle['profiles'] as Map?)?.cast<String, Map<String, dynamic>>() ??
                  <String, Map<String, dynamic>>{};
              final rooms = (battle['live_rooms'] as List? ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .toList();
              final room = rooms.first;
              final roomOwner = (room['owner_id'] ?? '').toString();
              final roomProfile = profiles[roomOwner] ?? const <String, dynamic>{};
              final ownerName = (roomProfile['display_name'] ?? roomProfile['username'] ?? 'ZOONL LIVE').toString();
              final ownerAvatar = (roomProfile['avatar_url'] ?? '').toString();
              final teamOne = participants.where((p) => (p['team_number'] as num?)?.toInt() == 1).toList();
              final teamTwo = participants.where((p) => (p['team_number'] as num?)?.toInt() == 2).toList();
              Widget playerFace(Map<String, dynamic> participant) {
                final uid = (participant['user_id'] ?? '').toString();
                final profile = profiles[uid] ?? const <String, dynamic>{};
                final avatar = (profile['avatar_url'] ?? '').toString();
                final name = (profile['display_name'] ?? profile['username'] ?? 'ZOONL User').toString();
                return Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircleAvatar(
                    radius: 29,
                    backgroundColor: const Color(0xFFE8DDF8),
                    backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                    child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Color(0xFF72519B)),
                  ),
                  const SizedBox(height: 4),
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
                ]));
              }
              return InkWell(
                onTap: () => _openPkLiveRoom(battle),
                borderRadius: BorderRadius.circular(20),
                child: _luxuryCard(
                  title: 'LIVE PK BATTLE • $type',
                  child: Column(children: [
                    _PkBattleLivePreview(
                      battleId: (battle['id'] as num).toInt(),
                      roomId: room['id'].toString(),
                      participants: participants,
                      profiles: profiles,
                      active: index == _activePkFeedIndex,
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      if (teamOne.isNotEmpty) playerFace(teamOne.first),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('VS', style: TextStyle(color: Color(0xFFB04B9D), fontWeight: FontWeight.w900, fontSize: 17)),
                      ),
                      if (teamTwo.isNotEmpty) playerFace(teamTwo.first),
                    ]),
                    const SizedBox(height: 9),
                    Row(children: [
                      if (ownerAvatar.startsWith('http'))
                        CircleAvatar(radius: 12, backgroundImage: NetworkImage(ownerAvatar))
                      else
                        const CircleAvatar(radius: 12, child: Icon(Icons.person, size: 14)),
                      const SizedBox(width: 7),
                      Expanded(child: Text(ownerName + ' • ' + (room['viewer_count'] ?? 0).toString() + ' viewers',
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700))),
                      const Icon(Icons.circle, color: Colors.redAccent, size: 9),
                      const SizedBox(width: 5),
                      const Text('LIVE', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w900)),
                    ]),
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(child: Text(teamOne.length.toString() + ' on Team 1',
                        style: const TextStyle(fontSize: 9, color: Colors.black54))),
                      Expanded(child: Text(teamTwo.length.toString() + ' on Team 2', textAlign: TextAlign.end,
                        style: const TextStyle(fontSize: 9, color: Colors.black54))),
                    ]),
                    const SizedBox(height: 5),
                    Text(duration > 0 ? duration.toString() + ' min match • Tap to enter live room' : 'Tap to enter live room',
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF7654A0))),
                  ]),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildAudioSection() => _activeRoomList('audio');

  Widget _buildVipHubSection() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _luxuryCard(
          title: 'VIP • SVIP • VVIP MEMBERSHIP STORE',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'View the real membership plans, 3D badges, durations and live Coin prices from the ZOONL Store.',
                style: TextStyle(color: Colors.white70, height: 1.35),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF8B5CF6),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SvipStoreScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.workspace_premium_rounded),
                  label: const Text(
                    'OPEN VIP / SVIP / VVIP STORE',
                    style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .35),
                  ),
                ),
              ),
            ],
          ),
        ),
        _luxuryCard(
          title: 'MY BACKUP REWARDS',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (store.backupStore.isEmpty)
                const Text(
                  'No saved rewards.',
                  style: TextStyle(color: Colors.white60),
                ),
              ...store.backupStore.map(
                (Map<String, dynamic> item) => ListTile(
                  title: Text('${item['name']} (${item['type']})'),
                  trailing: Switch(
                    value: item['equipped'] == true,
                    onChanged: (bool value) {
                      if (store.isLiveMode) {
                        _showMessage('Reward changes require server verification.');
                        return;
                      }
                      item['equipped'] = value;
                      store.refresh();
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        _luxuryCard(
          title: 'PRIVATE ROOMS',
          child: Column(
            children: store.privateRooms.map(
              (Map<String, dynamic> room) => ListTile(
                leading: const Icon(Icons.lock, color: Color(0xFF8B5CF6)),
                title: Text('Private Room ${room['roomId']}'),
                subtitle: const Text('Room key and access must be verified by the server.'),
              ),
            ).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildInboxScreen() {
    return InboxScreen(onOpenLive: widget.onSwitchToLive);
  }

  Widget _buildWalletAndEarningScreen() {
    // The bottom Wallet tab uses the verified server wallet and cash-out flow.
    // Coins remain in Top Up; this screen shows earned value and withdrawal status.
    return const CashOutScreen();
  }

  Widget _buildSupportAiScreen() {
    return ZoonlSupportAiScreen(
      supportEmail: store.supportEmail,
      supportContact: store.supportContact,
      hostingEmail: store.officialHostingEmail,
      hostingContact: store.officialHostingContact,
    );
  }

  Widget _buildProfileAndSettingsScreen() {
    return const ProfileSocialWalletScreen();
  }

  Widget _profileInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: const Color(0xFF8B5CF6)),
          const SizedBox(width: 10),
          SizedBox(
            width: 76,
            child: Text(label, style: const TextStyle(color: Colors.white70)),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _buildThreeDotModerationButton(
    Map<String, dynamic> streamer,
    String targetUserId,
  ) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (String action) {
        if (store.isLiveMode) {
          _showMessage(
            'Moderation in LIVE mode requires server authorization.',
          );
          return;
        }

        final List<dynamic> admins =
            streamer['roomAdmins'] as List<dynamic>? ??
                <dynamic>[];

        store.moderateUser(
          streamer: streamer,
          targetUserId: targetUserId,
          action: action,
          actorIsStreamer:
              store.currentUser['id']?.toString() ==
                  streamer['userId']?.toString(),
          actorIsAdmin: admins
              .map((dynamic id) => id.toString())
              .contains(
                store.currentUser['id']?.toString(),
              ),
          actorVipTier:
              store.currentUser['vipTier']?.toString() ?? 'NONE',
        );
      },
      itemBuilder: (_) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'MUTE',
          child: Text('Mute Chat'),
        ),
        PopupMenuItem<String>(
          value: 'UNMUTE',
          child: Text('Unmute Chat'),
        ),
        PopupMenuItem<String>(
          value: 'BLACKLIST',
          child: Text('Blacklist (Streamer Only)'),
        ),
        PopupMenuItem<String>(
          value: 'BOOT',
          child: Text('Boot from Room'),
        ),
      ],
    );
  }

  Widget _emptyState(String title, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: _luxuryCard(
          title: title,
          child: Text(
            message,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      ),
    );
  }

  Widget _luxuryCard({
    required String title,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFFFFFFFF),
            Color(0xFFF7F2FF),
            Color(0xFFEAF7FF),
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFFDCCFF4),
          width: 1.2,
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x227D68B0),
            blurRadius: 22,
            spreadRadius: 1,
            offset: Offset(0, 9),
          ),
          BoxShadow(
            color: Color(0xCCFFFFFF),
            blurRadius: 0,
            spreadRadius: -2,
            offset: Offset(-2, -2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF8B5CF6),
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                    letterSpacing: .55,
                    shadows: [Shadow(color: Color(0x668B5CF6), blurRadius: 8, offset: Offset(0, 1))],
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _PkBattleLivePreview extends StatefulWidget {
  const _PkBattleLivePreview({
    required this.battleId,
    required this.roomId,
    required this.participants,
    required this.profiles,
    required this.active,
  });

  final int battleId;
  final String roomId;
  final List<Map<String, dynamic>> participants;
  final Map<String, Map<String, dynamic>> profiles;
  final bool active;

  @override
  State<_PkBattleLivePreview> createState() => _PkBattleLivePreviewState();
}

class _PkBattleLivePreviewState extends State<_PkBattleLivePreview> {
  livekit.Room? _room;
  final Map<String, livekit.RemoteVideoTrack> _tracks = <String, livekit.RemoteVideoTrack>{};
  bool _connecting = false;
  String? _error;
  dynamic _scoreChannel;
  late List<Map<String, dynamic>> _liveParticipants;

  @override
  void initState() {
    super.initState();
    _liveParticipants = widget.participants.map((p) => Map<String, dynamic>.from(p)).toList();
    if (widget.active) {
      unawaited(_connect());
      unawaited(_subscribeScores());
    }
  }

  @override
  void didUpdateWidget(covariant _PkBattleLivePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (widget.active) {
      unawaited(_connect());
      unawaited(_subscribeScores());
    } else {
      unawaited(_disconnect());
      unawaited(_unsubscribeScores());
    }
  }

  Future<void> _subscribeScores() async {
    if (_scoreChannel != null) return;
    final channel = Backend.client.channel('pk_preview_scores_${widget.battleId}')
      .onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public', table: 'pk_participants',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'battle_id', value: widget.battleId),
        callback: (_) => unawaited(_refreshScores()),
      )
      .onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public', table: 'pk_participants',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'battle_id', value: widget.battleId),
        callback: (_) => unawaited(_refreshScores()),
      );
    _scoreChannel = channel;
    await channel.subscribe();
  }

  Future<void> _refreshScores() async {
    try {
      final rows = await Backend.client.from('pk_participants')
          .select('user_id,team_number,score').eq('battle_id', widget.battleId);
      if (!mounted || !widget.active) return;
      setState(() => _liveParticipants = List<Map<String, dynamic>>.from(
          (rows as List).map((row) => Map<String, dynamic>.from(row as Map))));
    } catch (error) {
      debugPrint('ZOONL_PK_SCORE_PREVIEW: $error');
    }
  }

  Future<void> _unsubscribeScores() async {
    final channel = _scoreChannel;
    _scoreChannel = null;
    if (channel != null) {
      try { await Backend.client.removeChannel(channel); } catch (_) {}
    }
  }

  void _onRoomChanged() {
    final room = _room;
    if (room == null) return;
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        if (!publication.subscribed) unawaited(publication.subscribe());
      }
      for (final publication in participant.audioTrackPublications) {
        if (!publication.subscribed) unawaited(publication.subscribe());
      }
    }
    final next = <String, livekit.RemoteVideoTrack>{};
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (publication.subscribed && track != null) {
          next[participant.identity] = track;
        }
      }
    }
    if (mounted) setState(() {
      _tracks
        ..clear()
        ..addAll(next);
    });
  }

  Future<void> _connect() async {
    if (!widget.active || _room != null || _connecting || !mounted) return;
    _connecting = true;
    try {
      final response = await Backend.client.functions.invoke(
        'livekit-token',
        body: <String, dynamic>{
          'pk_battle_id': widget.battleId,
          'watch_room_id': widget.roomId,
        },
      );
      if (!mounted || !widget.active) return;
      final data = Map<String, dynamic>.from(response.data as Map);
      final room = livekit.Room();
      _room = room;
      room.addListener(_onRoomChanged);
      await room.connect(
        data['url'] as String,
        data['token'] as String,
        roomOptions: const livekit.RoomOptions(adaptiveStream: true, dynacast: true),
      );
      _onRoomChanged();
      if (mounted) setState(() => _error = null);
    } catch (error) {
      debugPrint('ZOONL_PK_PREVIEW: $error');
      await _disconnect();
      if (mounted) setState(() => _error = 'Live preview reconnecting');
    } finally {
      _connecting = false;
    }
  }

  Future<void> _disconnect() async {
    final room = _room;
    _room = null;
    _tracks.clear();
    if (room != null) {
      room.removeListener(_onRoomChanged);
      try { await room.disconnect(); } catch (_) {}
      room.dispose();
    }
    if (mounted) setState(() {});
  }

  livekit.RemoteVideoTrack? _trackFor(String userId) => _tracks[userId];

  Widget _playerTile(Map<String, dynamic> participant) {
    final userId = (participant['user_id'] ?? '').toString();
    final profile = widget.profiles[userId] ?? const <String, dynamic>{};
    final avatar = (profile['avatar_url'] ?? '').toString();
    final name = (profile['display_name'] ?? profile['username'] ?? 'ZOONL Player').toString();
    final track = _trackFor(userId);
    return Expanded(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(fit: StackFit.expand, children: [
          if (track != null)
            livekit.VideoTrackRenderer(track, fit: livekit.VideoViewFit.cover)
          else
            ColoredBox(
              color: const Color(0xFF21172F),
              child: Stack(fit: StackFit.expand, children: [
                if (avatar.startsWith('http'))
                  Image.network(avatar, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                Center(child: _connecting
                    ? const CircularProgressIndicator(color: Color(0xFFFFD98A))
                    : const Icon(Icons.videocam_off_rounded, color: Colors.white60, size: 30)),
              ]),
            ),
          Positioned(left: 6, right: 6, bottom: 6, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(color: const Color(0xBB140F20), borderRadius: BorderRadius.circular(10)),
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
          )),
        ]),
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_unsubscribeScores());
    final room = _room;
    _room = null;
    if (room != null) {
      room.removeListener(_onRoomChanged);
      unawaited(room.disconnect());
      room.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final teamOne = _liveParticipants.where((p) => (p['team_number'] as num?)?.toInt() == 1).toList();
    final teamTwo = _liveParticipants.where((p) => (p['team_number'] as num?)?.toInt() == 2).toList();
    final left = teamOne.isNotEmpty ? teamOne.first : (_liveParticipants.isNotEmpty ? _liveParticipants.first : null);
    final right = teamTwo.isNotEmpty ? teamTwo.first : (_liveParticipants.length > 1 ? _liveParticipants[1] : null);
    final scoreOne = teamOne.fold<int>(0, (sum, p) => sum + ((p['score'] as num?)?.toInt() ?? 0));
    final scoreTwo = teamTwo.fold<int>(0, (sum, p) => sum + ((p['score'] as num?)?.toInt() ?? 0));
    return Column(children: [
      AspectRatio(
        aspectRatio: 16 / 9,
        child: Row(children: [
          if (left != null) _playerTile(left) else const Expanded(child: ColoredBox(color: Color(0xFF21172F))),
          const SizedBox(width: 3),
          if (right != null) _playerTile(right) else const Expanded(child: ColoredBox(color: Color(0xFF21172F))),
        ]),
      ),
      const SizedBox(height: 5),
      Row(children: [
        Text(scoreOne.toString(), style: const TextStyle(color: Color(0xFF8CDBFF), fontWeight: FontWeight.w900, fontSize: 12)),
        const SizedBox(width: 8),
        Expanded(child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LinearProgressIndicator(
            minHeight: 7,
            value: (scoreOne + scoreTwo) == 0 ? .5 : scoreOne / (scoreOne + scoreTwo),
            backgroundColor: const Color(0xFFFF7196),
            valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF65C9FF)),
          ),
        )),
        const SizedBox(width: 8),
        Text(scoreTwo.toString(), style: const TextStyle(color: Color(0xFFFF9BB3), fontWeight: FontWeight.w900, fontSize: 12)),
        const SizedBox(width: 8),
        const Text('LIVE PK', style: TextStyle(color: Color(0xFFE9234F), fontWeight: FontWeight.w900, fontSize: 9)),
      ]),
      if (_error != null)
        Align(alignment: Alignment.centerLeft, child: Text(_error!,
          style: const TextStyle(color: Colors.white54, fontSize: 9))),
    ]);
  }
}
