import 'dart:async';
import 'dart:math';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:video_player/video_player.dart';

import 'app_entry.dart' as entry;
import 'core/app_config.dart';
import 'core/backend.dart';
import 'core/zoonl_theme.dart';
import 'profile_edit_screen.dart';
import 'profile_social_wallet_screen.dart';
import 'feature_hub_screen.dart';
import 'settings_center_screen.dart';
import 'user_search_screen.dart';
import 'svip_store_screen.dart';
import 'features/live_screen.dart';
import 'private_inbox_screen.dart';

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

  int topTabIndex = 0;
  int bottomIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.checkTrialExpiryAndMoveToBackup();
    store.addListener(_onStoreChanged);
    _startPresenceHeartbeat();
    _touchPresence();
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

  Future<void> _markPresenceOffline() async {
    if (Backend.currentUserId == null) return;
    try {
      await Backend.client.rpc('set_zoonl_presence_offline');
    } catch (_) {
      // Call availability fails closed if the heartbeat becomes stale.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPresenceHeartbeat();
      _touchPresence();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _presenceTimer?.cancel();
      _presenceTimer = null;
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached) {
        unawaited(_markPresenceOffline());
      }
    }
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic>? welcome =
        store.pendingNewIdWelcome;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: <Widget>[
          SafeArea(
            child: Column(
              children: <Widget>[
                _buildModeBanner(),
                if (store.activeGlobalGiftBanner != null)
                  _buildGlobalGiftBanner(
                    store.activeGlobalGiftBanner!,
                  ),
                if (bottomIndex == 0) _buildTopActionBar(),
                if (bottomIndex == 0) _buildTopSectionTabs(),
                Expanded(
                  child: ZoonlCompleteBody(
                    topTabIndex: topTabIndex,
                    bottomIndex: bottomIndex,
                    onSwitchToLive: () {
                      setState(() {
                        bottomIndex = 0;
                        topTabIndex = 2;
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            right: 12,
            bottom: 110,
            child: _buildFloatingAdminFriendBubble(),
          ),
          if (welcome != null) _buildNewIdWelcomeOverlay(welcome),
        ],
      ),
      bottomNavigationBar: _buildBottomBar(),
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
      <String, String>{'label': 'Home', 'image': '1796823230748.png'},
      <String, String>{'label': 'Short Video', 'image': '1796822898850.png'},
      <String, String>{'label': 'Live', 'image': '1796890838897.png'},
      <String, String>{'label': 'PK', 'image': '1796822922687.png'},
      <String, String>{'label': 'Audio', 'image': '1796822822924.png'},
    ];

    return SizedBox(
      height: 92,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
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
                width: 68,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const SizedBox(
                      width: 54,
                      height: 54,
                      child: Icon(
                        Icons.workspace_premium_rounded,
                        size: 43,
                        color: Color(0xFFFFD36E),
                      ),
                    ),
                    Text(
                      'VIP Hub',
                      maxLines: 1,
                      style: TextStyle(
                        color: active
                            ? const Color(0xFFFFD36E)
                            : const Color(0xFFE8D8B4),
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
              width: 68,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  SizedBox(
                    width: 58,
                    height: 58,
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
                          ? const Color(0xFFFFD36E)
                          : const Color(0xFFE8EEF2),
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
                        color: const Color(0xFF4BC2B0),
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

  Widget _buildFloatingAdminFriendBubble() {
    final List<Map<String, dynamic>> liveTargets =
        <Map<String, dynamic>>[
      ...store.adminAssignedStreamers.where(
        (Map<String, dynamic> item) => item['isLive'] == true,
      ),
      ...store.friendsList.where(
        (Map<String, dynamic> item) => item['isLive'] == true,
      ),
    ];

    return GestureDetector(
      onTap: () {
        showModalBottomSheet<void>(
          context: context,
          backgroundColor: const Color(0xFFFFFFFF),
          builder: (_) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Admin Streamers & Friends Live Now',
                    style: TextStyle(
                      color: Color(0xFF8B5CF6),
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (liveTargets.isEmpty)
                    const Text(
                      'No live friends or assigned streamers.',
                      style: TextStyle(color: Colors.white70),
                    )
                  else
                    ...liveTargets.map(
                      (Map<String, dynamic> item) {
                        return ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFF35C6D0),
                            child: Icon(
                              Icons.live_tv,
                              color: Colors.white,
                            ),
                          ),
                          title: Text(
                            '${item['name']} (ID: ${item['id']})',
                            style: const TextStyle(
                              color: Colors.white,
                            ),
                          ),
                          subtitle: const Text(
                            'LIVE NOW',
                            style: TextStyle(
                              color: Color(0xFF00E676),
                            ),
                          ),
                          onTap: () {
                            Navigator.pop(context);
                            setState(() {
                              bottomIndex = 0;
                              topTabIndex = 2;
                            });
                          },
                        );
                      },
                    ),
                ],
              ),
            );
          },
        );
      },
      child: Container(
        width: 48,
        height: 48,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: <Color>[
              Color(0xFF8B5CF6),
              Color(0xFF35C6D0),
            ],
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Color(0x557B68A0),
              blurRadius: 8,
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            const Icon(Icons.radar, color: Colors.white),
            if (liveTargets.isNotEmpty)
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                    color: Colors.redAccent,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${liveTargets.length}',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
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
                    colors: <Color>[Color(0xFF7899A9), Color(0xFF4A687A)],
                  )
                : null,
            border: selected
                ? Border.all(color: const Color(0xFFE8D49A), width: 0.8)
                : null,
            boxShadow: selected
                ? const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x4476D9CA),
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
                      ? const Color(0xFFFFE6A6)
                      : const Color(0xFFF0F6F8),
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
                  color: selected
                      ? const Color(0xFFFFE6A6)
                      : const Color(0xFFF2F7F9),
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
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
                    Color(0xFF607D8B),
                    Color(0xFF405B6D),
                    Color(0xFF2B4051),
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
                    color: Color(0x44000000),
                    blurRadius: 13,
                    offset: Offset(0, -3),
                  ),
                  BoxShadow(
                    color: Color(0x337CE2D4),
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
                    }),
                  ),
                  _bottomDesignItem(
                    imageName: '1796823194239.png',
                    label: 'Message',
                    destination: 1,
                    fallbackIcon: Icons.mail_outline,
                  ),
                  const SizedBox(width: 58),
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
            Positioned(
              top: 0,
              child: GestureDetector(
                onTap: _openCenterLiveStartSheet,
                child: Container(
                  width: 58,
                  height: 58,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        Color(0xFFFFF0C2),
                        Color(0xFFE4C77E),
                        Color(0xFF76D9CA),
                      ],
                    ),
                    border: Border.all(
                      color: const Color(0xFFFFF8E5),
                      width: 1.7,
                    ),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x55000000),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                      BoxShadow(
                        color: Color(0x5576D9CA),
                        blurRadius: 13,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF496777),
                      border: Border.all(
                        color: const Color(0xFFE8D49A),
                        width: 1,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.network(
                      '${_cosmetics3dBase}1796823242642.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.videocam_rounded,
                        color: Color(0xFFFFE6A6),
                        size: 29,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openCenterLiveStartSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFFF7F2FF),
      builder: (BuildContext sheetContext) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text(
                'Start Broadcast Mode',
                style: TextStyle(
                  color: Color(0xFF8B5CF6),
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(
                  Icons.live_tv,
                  color: Color(0xFF8B5CF6),
                ),
                title: const Text('Video Live'),
                subtitle: const Text(
                  'Owner or approved Host (18+)',
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (!store.canStartLive()) {
                    _showMessage(
                      'Live के लिए Owner या approved Host status जरूरी है।',
                    );
                    return;
                  }
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LiveScreen(
                        userName: store.currentUser['name']?.toString() ?? 'ZOONL User',
                        userId: store.currentUser['id']?.toString() ?? '',
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.graphic_eq,
                  color: Color(0xFF35C6D0),
                ),
                title: const Text('Audio Room'),
                subtitle: const Text(
                  'Audio room seats and call requests',
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (!store.canStartLive()) {
                    _showMessage(
                      'Live ke liye Level 5 ya verified streamer status chahiye.',
                    );
                    return;
                  }
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LiveScreen(
                        userName: store.currentUser['name']?.toString() ?? 'ZOONL User',
                        userId: store.currentUser['id']?.toString() ?? '',
                        roomType: 'audio',
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.vpn_key,
                  color: Colors.amberAccent,
                ),
                title: const Text('Private Room'),
                subtitle: const Text(
                  'Secure server key and invitation required',
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showMessage(
                    'Private Room needs secure server integration.',
                  );
                },
              ),
            ],
          ),
        );
      },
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
  final VoidCallback onSwitchToLive;

  const ZoonlCompleteBody({
    super.key,
    required this.topTabIndex,
    required this.bottomIndex,
    required this.onSwitchToLive,
  });

  @override
  State<ZoonlCompleteBody> createState() =>
      _ZoonlCompleteBodyState();
}

class _ZoonlCompleteBodyState extends State<ZoonlCompleteBody> {
  final ZoonlStore store = ZoonlStore.instance;

  String selectedVideoFilter = 'VIP Velvet Glow';
  bool recordingShort = false;

  final TextEditingController shortCaptionCtrl =
      TextEditingController();
  final ImagePicker _shortPicker = ImagePicker();
  XFile? _selectedShortVideo;
  VideoPlayerController? _shortPreviewController;
  bool _shortUploading = false;
  bool _shortLoading = true;
  List<Map<String, dynamic>> _remoteShortVideos = <Map<String, dynamic>>[];
  bool _audioRoomsLoading = false;
  List<Map<String, dynamic>> _remoteAudioRooms = <Map<String, dynamic>>[];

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
  bool aiExpanded = false;
  bool femaleVoiceEnabled = true;

  String selectedAiAnswer =
      'ZOONL LIVE Support. Select a topic below.';

  final List<Map<String, String>> aiQuickPrompts =
      <Map<String, String>>[
    <String, String>{
      'q': '65% Earning & payout rule',
      'a': 'Streamer earnings must be calculated from verified server-side gift transactions. Real payouts require an approved server ledger.',
    },
    <String, String>{
      'q': 'Direct Hosting vs Agency registration',
      'a': 'Direct hosting and agency registration require server-side application review and approval.',
    },
    <String, String>{
      'q': 'Level 1 vs Level 5 Live rule',
      'a': 'Verified Streamers may qualify at Level 1. Normal accounts need the configured minimum level.',
    },
    <String, String>{
      'q': 'Admin Mute & Blacklist rule',
      'a': 'Room moderation permissions must be checked against trusted server-side room roles.',
    },
    <String, String>{
      'q': 'Private Room',
      'a': 'Private rooms require server-generated access keys, invitations and server-side validation.',
    },
    <String, String>{
      'q': 'Crown / Demon and Color Star',
      'a': 'Stars and streamer crown levels are calculated from verified coin activity.',
    },
    <String, String>{
      'q': 'New ID trial',
      'a': 'Trial rewards must have an expiry and must not create real Coins or wallet credit.',
    },
    <String, String>{
      'q': 'Owner permanent ban',
      'a': 'Owner actions require a trusted server-side Owner role. A public account ID is not authorization.',
    },
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_loadShortVideos());
    if (widget.topTabIndex == 4 && widget.bottomIndex == 0) {
      unawaited(_loadAudioRooms());
    }
  }

  @override
  void didUpdateWidget(covariant ZoonlCompleteBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.bottomIndex == 0 &&
        widget.topTabIndex == 4 &&
        (oldWidget.topTabIndex != 4 || oldWidget.bottomIndex != 0)) {
      unawaited(_loadAudioRooms());
    }
  }

  @override
  void dispose() {
    _shortPreviewController?.dispose();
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
        return const FeatureHubScreen();
      case 1:
        return _buildShortVideoSection();
      case 2:
        return _buildLiveSection();
      case 3:
        return _buildPkSection();
      case 4:
        return _buildAudioSection();
      default:
        return _buildVipHubSection();
    }
  }

  Future<void> _loadShortVideos() async {
    try {
      final rows = await Backend.client
          .from('short_videos')
          .select('id,user_id,storage_path,video_url,caption,filter_name,duration_seconds,likes_count,created_at')
          .eq('is_public', true)
          .order('created_at', ascending: false)
          .limit(30);
      final videos = (rows as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      final ids = videos
          .map((row) => row['user_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();
      final profiles = <String, Map<String, dynamic>>{};
      final publicProfiles = <String, Map<String, dynamic>>{};
      if (ids.isNotEmpty) {
        final profileRows = await Backend.client
            .from('profiles')
            .select('id,display_name,avatar_url')
            .inFilter('id', ids);
        for (final row in profileRows as List) {
          final item = Map<String, dynamic>.from(row as Map);
          profiles[item['id'].toString()] = item;
        }
        try {
          final publicRows = await Backend.client
              .from('user_public_profiles')
              .select('user_id,zoonl_id')
              .inFilter('user_id', ids);
          for (final row in publicRows as List) {
            final item = Map<String, dynamic>.from(row as Map);
            publicProfiles[item['user_id'].toString()] = item;
          }
        } catch (_) {
          // Public IDs are optional; video playback must not depend on them.
        }
      }
      for (final video in videos) {
        final id = video['user_id']?.toString() ?? '';
        video['display_name'] = profiles[id]?['display_name'] ?? 'ZOONL User';
        video['avatar_url'] = profiles[id]?['avatar_url'] ?? '';
        video['zoonl_id'] = publicProfiles[id]?['zoonl_id'] ?? '';
      }
      if (!mounted) return;
      setState(() {
        _remoteShortVideos = videos;
        _shortLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _shortLoading = false);
      _showMessage('Short videos could not load: $error');
    }
  }

  Future<void> _pickShortVideo(ImageSource source) async {
    try {
      final picked = await _shortPicker.pickVideo(
        source: source,
        maxDuration: const Duration(seconds: 60),
      );
      if (picked == null) return;
      final controller = VideoPlayerController.file(File(picked.path));
      await controller.initialize();
      final seconds = controller.value.duration.inSeconds;
      if (seconds < 1 || seconds > 60) {
        await controller.dispose();
        _showMessage('Choose a video between 1 and 60 seconds.');
        return;
      }
      final previous = _shortPreviewController;
      if (mounted) {
        setState(() {
          _selectedShortVideo = picked;
          _shortPreviewController = controller;
        });
      } else {
        await controller.dispose();
      }
      await previous?.dispose();
    } catch (error) {
      _showMessage('Video could not be selected: $error');
    }
  }

  Future<void> _uploadShortVideo() async {
    final userId = Backend.currentUserId;
    final picked = _selectedShortVideo;
    final controller = _shortPreviewController;
    if (userId == null) {
      _showMessage('Sign in before uploading a Short.');
      return;
    }
    if (picked == null || controller == null || !controller.value.isInitialized) {
      _showMessage('Choose or record a video first.');
      return;
    }
    final duration = controller.value.duration.inSeconds;
    if (duration < 1 || duration > 60) {
      _showMessage('Short videos must be between 1 and 60 seconds.');
      return;
    }

    var stage = 'reading video';
    var uploaded = false;
    String? storagePath;
    if (mounted) setState(() => _shortUploading = true);
    try {
      // XFile.readAsBytes also handles Android content:// picker sources.
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) throw StateError('The selected video file is empty.');
      if (bytes.length > 100 * 1024 * 1024) {
        throw StateError('Video is larger than the 100 MB upload limit. Choose a smaller video.');
      }

      final fileName = picked.name.toLowerCase();
      final pathName = picked.path.toLowerCase();
      final extension = fileName.contains('.')
          ? fileName.split('.').last
          : pathName.contains('.')
              ? pathName.split('.').last
              : 'mp4';
      final safeExtension = const ['mp4', 'mov', 'webm'].contains(extension)
          ? extension
          : 'mp4';
      final contentType = safeExtension == 'mov'
          ? 'video/quicktime'
          : safeExtension == 'webm'
              ? 'video/webm'
              : 'video/mp4';
      storagePath = '$userId/${DateTime.now().microsecondsSinceEpoch}.$safeExtension';

      stage = 'uploading video to ZOONL Storage';
      await Backend.client.storage.from('zoonl-shorts').uploadBinary(
        storagePath,
        bytes,
        fileOptions: FileOptions(
          cacheControl: '3600',
          contentType: contentType,
          upsert: false,
        ),
      );
      uploaded = true;

      final videoUrl = Backend.client.storage
          .from('zoonl-shorts')
          .getPublicUrl(storagePath);
      stage = 'publishing Short to the feed';
      await Backend.client.from('short_videos').insert({
        'user_id': userId,
        'storage_path': storagePath,
        'video_url': videoUrl,
        'caption': shortCaptionCtrl.text.trim(),
        'filter_name': selectedVideoFilter,
        'duration_seconds': duration,
        'is_public': true,
        'likes_count': 0,
        'is_filter_baked': false,
      });

      shortCaptionCtrl.clear();
      final old = _shortPreviewController;
      if (mounted) {
        setState(() {
          _selectedShortVideo = null;
          _shortPreviewController = null;
        });
      }
      await old?.dispose();
      await _loadShortVideos();
      _showMessage('Short uploaded successfully.');
    } catch (error) {
      if (uploaded && storagePath != null) {
        try {
          await Backend.client.storage.from('zoonl-shorts').remove([storagePath]);
        } catch (_) {}
      }
      _showMessage('Short failed while $stage: $error');
    } finally {
      if (mounted) setState(() => _shortUploading = false);
    }
  }

  Future<void> _toggleShortVideoLike(Map<String, dynamic> video) async {
    final id = video['id']?.toString() ?? '';
    if (id.isEmpty) return;
    try {
      final response = await Backend.client.rpc(
        'toggle_short_video_like',
        params: {'p_video_id': id},
      );
      if (response is Map) {
        final result = Map<String, dynamic>.from(response);
        if (!mounted) return;
        setState(() {
          video['likes_count'] = result['likes_count'] ?? video['likes_count'] ?? 0;
          video['liked_by_me'] = result['liked'] == true;
        });
      }
    } catch (error) {
      _showMessage('Like could not be updated: $error');
    }
  }

  Future<void> _loadAudioRooms() async {
    if (_audioRoomsLoading) return;
    if (mounted) setState(() => _audioRoomsLoading = true);
    try {
      final rows = await Backend.client
          .from('live_rooms')
          .select('id,owner_id,room_name,viewer_count,created_at,poster_url')
          .eq('is_live', true)
          .eq('room_type', 'audio')
          .order('created_at', ascending: false)
          .limit(30);
      final rooms = (rows as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      final ids = rooms
          .map((row) => row['owner_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();
      if (ids.isNotEmpty) {
        final profiles = await Backend.client
            .from('profiles')
            .select('id,display_name,avatar_url')
            .inFilter('id', ids);
        final byId = <String, Map<String, dynamic>>{};
        for (final row in profiles as List) {
          final item = Map<String, dynamic>.from(row as Map);
          byId[item['id'].toString()] = item;
        }
        for (final room in rooms) {
          final owner = byId[room['owner_id'].toString()];
          room['host_name'] = owner?['display_name'] ?? 'ZOONL Host';
          room['host_avatar'] = owner?['avatar_url'] ?? '';
        }
      }
      if (!mounted) return;
      setState(() {
        _remoteAudioRooms = rooms;
        _audioRoomsLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _audioRoomsLoading = false);
      _showMessage('Audio broadcasts could not load: $error');
    }
  }

  Future<void> _startAudioBroadcast() async {
    if (!store.canStartLive()) {
      _showMessage('Audio broadcast requires an approved Host account.');
      return;
    }
    final userId = Backend.currentUserId;
    if (userId == null) {
      _showMessage('Sign in before starting an audio broadcast.');
      return;
    }
    try {
      final profile = await Backend.client
          .from('profiles')
          .select('display_name')
          .eq('id', userId)
          .maybeSingle();
      final name = (profile?['display_name'] ??
              store.currentUser['name'] ??
              'ZOONL User')
          .toString();
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => LiveScreen(
            userName: name,
            userId: userId,
            roomType: 'audio',
          ),
        ),
      );
      await _loadAudioRooms();
    } catch (error) {
      _showMessage('Audio broadcast could not start: $error');
    }
  }

  Future<void> _joinAudioRoom(Map<String, dynamic> room) async {
    final userId = Backend.currentUserId;
    if (userId == null) {
      _showMessage('Sign in before joining an audio broadcast.');
      return;
    }
    try {
      final profile = await Backend.client
          .from('profiles')
          .select('display_name')
          .eq('id', userId)
          .maybeSingle();
      final name = (profile?['display_name'] ??
              store.currentUser['name'] ??
              'ZOONL User')
          .toString();
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => LiveScreen(
            userName: name,
            userId: userId,
            joinRoomId: room['id'].toString(),
            roomType: 'audio',
          ),
        ),
      );
      await _loadAudioRooms();
    } catch (error) {
      _showMessage('Audio broadcast could not be opened: $error');
    }
  }

  Widget _buildShortVideoSection() {
    const filters = <String>[
      'Natural',
      'VIP Velvet Glow',
      'Golden Rose LUT',
      'Neon Cyber',
      'Soft Porcelain',
    ];
    final preview = _shortPreviewController;
    return RefreshIndicator(
      onRefresh: _loadShortVideos,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: <Widget>[
          _luxuryCard(
            title: 'Short Video Studio • 60 seconds maximum',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: filters.map((filter) => ChoiceChip(
                    label: Text(filter),
                    selected: selectedVideoFilter == filter,
                    onSelected: (_) => setState(() => selectedVideoFilter = filter),
                  )).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: shortCaptionCtrl,
                  maxLength: 180,
                  decoration: const InputDecoration(
                    hintText: 'Write a caption...',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_selectedShortVideo != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${_selectedShortVideo!.name} • ${preview?.value.duration.inSeconds ?? 0}s',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFF8B5CF6), fontSize: 11),
                  ),
                  if (preview != null && preview.value.isInitialized)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: AspectRatio(
                        aspectRatio: preview.value.aspectRatio,
                        child: VideoPlayer(preview),
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _shortUploading ? null : () => _pickShortVideo(ImageSource.gallery),
                      icon: const Icon(Icons.video_library_rounded),
                      label: const Text('Choose video'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _shortUploading ? null : () => _pickShortVideo(ImageSource.camera),
                      icon: const Icon(Icons.videocam_rounded),
                      label: const Text('Record video'),
                    ),
                    if (_selectedShortVideo != null)
                      TextButton(
                        onPressed: _shortUploading ? null : () async {
                          final old = _shortPreviewController;
                          setState(() {
                            _selectedShortVideo = null;
                            _shortPreviewController = null;
                          });
                          await old?.dispose();
                        },
                        child: const Text('Remove'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _shortUploading ? null : _uploadShortVideo,
                    icon: _shortUploading
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.cloud_upload_rounded),
                    label: Text(_shortUploading ? 'Uploading...' : 'Post Short'),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Videos are uploaded to your own folder in ZOONL Storage. Public Shorts are shown in the feed.',
                  style: TextStyle(fontSize: 10, color: Colors.black54),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            const Expanded(child: Text('SHORT VIDEO FEED', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .8))),
            IconButton(onPressed: _loadShortVideos, icon: const Icon(Icons.refresh_rounded)),
          ]),
          if (_shortLoading)
            const Center(child: Padding(
              padding: EdgeInsets.all(22),
              child: CircularProgressIndicator(),
            ))
          else if (_remoteShortVideos.isEmpty)
            _emptyState('No short videos yet', 'Uploaded public Shorts will appear here.')
          else
            ..._remoteShortVideos.map((video) => _ShortVideoFeedCard(
              video: video,
              onLike: () => _toggleShortVideoLike(video),
            )),
        ],
      ),
    );
  }

  Widget _buildAudioSection() {
    return RefreshIndicator(
      onRefresh: _loadAudioRooms,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _luxuryCard(
            title: 'AUDIO BROADCAST',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Join a live audio room or start your own broadcast. Each room has one host seat and seven guest seats.'),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _startAudioBroadcast,
                    icon: const Icon(Icons.graphic_eq_rounded),
                    label: const Text('Start Audio Broadcast'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_audioRoomsLoading)
            const Center(child: Padding(padding: EdgeInsets.all(22), child: CircularProgressIndicator()))
          else if (_remoteAudioRooms.isEmpty)
            _emptyState('No audio broadcasts live', 'Active audio rooms will appear here when hosts go live.')
          else
            ..._remoteAudioRooms.map((room) => _luxuryCard(
              title: (room['room_name'] ?? 'Audio Broadcast').toString(),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 23,
                    backgroundImage: (room['host_avatar'] ?? '').toString().startsWith('http')
                        ? NetworkImage(room['host_avatar'].toString())
                        : null,
                    child: (room['host_avatar'] ?? '').toString().startsWith('http')
                        ? null
                        : const Icon(Icons.person),
                  ),
                  const SizedBox(width: 9),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((room['host_name'] ?? 'ZOONL Host').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text('LIVE • ${room['viewer_count'] ?? 0} viewers', style: const TextStyle(fontSize: 10, color: Colors.black54)),
                    ],
                  )),
                  FilledButton(
                    onPressed: () => _joinAudioRoom(room),
                    child: const Text('JOIN'),
                  ),
                ],
              ),
            )),
        ],
      ),
    );
  }

  Widget _buildLiveSection() {
    final Map<String, dynamic>? activeStreamer =
        _findStreamer('VIDEO');

    if (activeStreamer == null) {
      return _emptyState(
        'No video streamer available',
        'Live streamers will appear here when supplied by the server or added to the TEST session.',
      );
    }

    final Map<String, dynamic> crownInfo =
        store.resolveStreamerCrownOrDemon(
      (activeStreamer['receivedCoins'] as num?)?.toInt() ?? 0,
    );

    final Map<String, dynamic> starInfo = store.resolveColorStar(
      (store.currentUser['sentCoins'] as num?)?.toInt() ?? 0,
    );

    final List<dynamic> allGifters =
        (activeStreamer['giftersHistory'] as List<dynamic>?) ??
            <dynamic>[];

    final List<dynamic> filteredGifters = allGifters
        .where(
          (dynamic gifter) =>
              gifter is Map && gifter['period'] == historyPeriod,
        )
        .toList();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _luxuryCard(
          title:
              '${activeStreamer['name']} (ID: ${activeStreamer['userId']}) • ${crownInfo['title']}',
          trailing: _buildThreeDotModerationButton(
            activeStreamer,
            activeStreamer['userId'].toString(),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 6,
                children: <String>[
                  'DAILY',
                  'WEEKLY',
                  'MONTHLY',
                ].map((String period) {
                  return ChoiceChip(
                    label: Text(period),
                    selected: historyPeriod == period,
                    onSelected: (_) {
                      setState(() => historyPeriod = period);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 6),
              Text(
                'Top 10 & All Senders ($historyPeriod): '
                '${filteredGifters.take(10).map((dynamic g) => '${g['name']} (${g['coins']})').join(', ')}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF8B5CF6),
                ),
              ),
              const Divider(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    flex: 2,
                    child: Container(
                      height: 170,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF5FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFF8B5CF6),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            'Streamer Live (${camMuted ? "Cam Off" : "Cam On"} • ${micMuted ? "Mic Off" : "Mic On"})',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text('Color Star: ${starInfo['label']}'),
                          Row(
                            mainAxisAlignment:
                                MainAxisAlignment.spaceEvenly,
                            children: <Widget>[
                              IconButton(
                                icon: Icon(
                                  micMuted
                                      ? Icons.mic_off
                                      : Icons.mic,
                                ),
                                onPressed: () {
                                  setState(() {
                                    micMuted = !micMuted;
                                  });
                                },
                              ),
                              IconButton(
                                icon: Icon(
                                  camMuted
                                      ? Icons.videocam_off
                                      : Icons.videocam,
                                ),
                                onPressed: () {
                                  setState(() {
                                    camMuted = !camMuted;
                                  });
                                },
                              ),
                              Switch(
                                value:
                                    activeStreamer['videoCallOpen'] == true,
                                onChanged: (bool value) {
                                  if (store.isLiveMode) {
                                    _showMessage(
                                      'Call settings require server authorization.',
                                    );
                                    return;
                                  }
                                  activeStreamer['videoCallOpen'] = value;
                                  store.refresh();
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (activeStreamer['videoCallOpen'] == true)
                    Expanded(
                      flex: 1,
                      child: Container(
                        height: 170,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF7F2FF),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFF35C6D0),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            const Text(
                              'Side Guest',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white70,
                              ),
                            ),
                            Text(
                              '${activeStreamer['guestName'] ?? 'No Guest'}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                            DropdownButton<String>(
                              isExpanded: true,
                              value: <String>['VIDEO', 'AUDIO']
                                      .contains(
                                activeStreamer['guestCallMode'],
                              )
                                  ? activeStreamer['guestCallMode']
                                      as String
                                  : 'VIDEO',
                              items: const <DropdownMenuItem<String>>[
                                DropdownMenuItem<String>(
                                  value: 'VIDEO',
                                  child: Text('Video Call'),
                                ),
                                DropdownMenuItem<String>(
                                  value: 'AUDIO',
                                  child: Text('Audio Call'),
                                ),
                              ],
                              onChanged: (String? value) {
                                if (value == null ||
                                    store.isLiveMode) {
                                  return;
                                }
                                activeStreamer['guestCallMode'] = value;
                                store.refresh();
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'VIP Beauty Filter Controls',
                style: TextStyle(
                  color: Color(0xFF8B5CF6),
                  fontWeight: FontWeight.bold,
                ),
              ),
              Slider(
                value: skinSmooth,
                onChanged: (double value) {
                  setState(() => skinSmooth = value);
                },
              ),
              Slider(
                value: faceSize,
                onChanged: (double value) {
                  setState(() => faceSize = value);
                },
              ),
              Slider(
                value: eyeSize,
                onChanged: (double value) {
                  setState(() => eyeSize = value);
                },
              ),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  Chip(label: Text('Lens: $eyeLens')),
                  Chip(label: Text('Eye Color: $eyeColor')),
                  Chip(label: Text('Makeup: $makeupPreset')),
                ],
              ),
              const SizedBox(height: 8),
              _buildGiftControls(activeStreamer),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGiftControls(Map<String, dynamic> streamer) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          'Original Gift System',
          style: TextStyle(
            color: Color(0xFF8B5CF6),
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Text('Available Coins: ${store.currentUser['coins'] ?? 0}'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            _giftButton(streamer, 'Golden Rose', 100),
            _giftButton(streamer, 'Golden Heart', 300),
            _giftButton(streamer, 'Diamond Heart', 1500),
            _giftButton(streamer, 'Royal Castle', 85000),
          ],
        ),
        if (store.isLiveMode)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'LIVE MODE: Gifts require a verified server transaction. No local balance will be changed.',
              style: TextStyle(
                color: Colors.orangeAccent,
                fontSize: 11,
              ),
            ),
          )
        else
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'TEST MODE: Gift transactions update only this test session.',
              style: TextStyle(
                color: Color(0xFF8B5CF6),
                fontSize: 11,
              ),
            ),
          ),
      ],
    );
  }

  Widget _giftButton(
    Map<String, dynamic> streamer,
    String giftName,
    int coins,
  ) {
    return OutlinedButton(
      onPressed: () async {
        if (!store.isLiveMode) {
          final bool sent = store.sendGift(
            streamer: streamer,
            giftName: giftName,
            giftCoins: coins,
          );
          _showMessage(
            sent
                ? '$giftName sent in TEST mode.'
                : 'Insufficient test Coins or invalid test session.',
          );
          return;
        }

        final String roomId = (streamer['roomId'] ?? '').toString();
        if (roomId.isEmpty) {
          _showMessage('This streamer has no active Supabase live room.');
          return;
        }

        try {
          final gift = await Backend.client
              .from('gifts')
              .select('id, coin_price')
              .eq('gift_name', giftName)
              .eq('is_active', true)
              .maybeSingle();

          if (gift == null) {
            _showMessage('$giftName is not in the active Supabase gift catalog.');
            return;
          }

          final result = await Backend.client.rpc(
            'send_live_gift',
            params: <String, dynamic>{
              'p_gift_id': gift['id'],
              'p_room_id': roomId,
              'p_quantity': 1,
            },
          );

          final wallet = await Backend.client
              .from('wallets')
              .select('coins, diamonds')
              .eq('user_id', Backend.currentUserId!)
              .maybeSingle();

          if (wallet != null) {
            store.currentUser['coins'] =
                (wallet['coins'] as num?)?.toInt() ?? 0;
            store.currentUser['diamonds'] =
                (wallet['diamonds'] as num?)?.toInt() ?? 0;
            store.refresh();
          }
          _showMessage('$giftName sent successfully from the Supabase wallet.');
        } catch (error) {
          _showMessage('Gift failed: $error');
        }
      },
      child: Text('$giftName • $coins'),
    );
  }

  Widget _buildPkSection() {
    final int slots = pkModeSelected == '6P'
        ? 6
        : pkModeSelected == '4GRID'
            ? 4
            : pkModeSelected == '3P'
                ? 3
                : 2;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _luxuryCard(
          title: 'PK Battle Arena',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 8,
                children: <String>[
                  '6P',
                  '3P',
                  '2P',
                  'TRAIN',
                  '4GRID',
                ].map((String mode) {
                  return ChoiceChip(
                    label: Text(mode),
                    selected: pkModeSelected == mode,
                    onSelected: (_) {
                      setState(() => pkModeSelected = mode);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Text('Selected PK Mode: $pkModeSelected'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: List<Widget>.generate(slots, (int index) {
                  return Container(
                    width: 140,
                    height: 80,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF5FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF8B5CF6),
                      ),
                    ),
                    child: Text(
                      'Slot ${index + 1} ($pkModeSelected)',
                    ),
                  );
                }),
              ),
              const SizedBox(height: 8),
              const Text(
                'PK invitations, live score sync and participant connections require the live-room service.',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAudioSection() {
    final Map<String, dynamic>? audioRoom =
        _findStreamer('AUDIO');

    if (audioRoom == null) {
      return _emptyState(
        'No audio room available',
        'Audio rooms will appear here when supplied by the server or added to a TEST session.',
      );
    }

    final List<Map<String, dynamic>> seats =
        (audioRoom['seats'] as List<dynamic>? ?? <dynamic>[])
            .whereType<Map>()
            .map(
              (Map seat) => Map<String, dynamic>.from(seat),
            )
            .toList();

    final List<dynamic> requests =
        audioRoom['pendingCallRequests'] as List<dynamic>? ??
            <dynamic>[];

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _luxuryCard(
          title:
              '${audioRoom['name']} • Audio Room (${seats.length} Seats)',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton(
                icon: const Icon(
                  Icons.add_circle,
                  color: Color(0xFF8B5CF6),
                ),
                onPressed: () {
                  if (store.isLiveMode) {
                    _showMessage(
                      'Audio seat changes require server authorization.',
                    );
                    return;
                  }
                  audioRoom['plusOpen'] =
                      audioRoom['plusOpen'] != true;
                  store.refresh();
                },
              ),
              IconButton(
                icon: const Icon(
                  Icons.phone_in_talk,
                  color: Color(0xFF00E676),
                ),
                onPressed: () {
                  if (store.isLiveMode) {
                    _showMessage(
                      'Call requests require the live-room service.',
                    );
                    return;
                  }
                  audioRoom['callRequestOpen'] =
                      audioRoom['callRequestOpen'] != true;
                  store.refresh();
                },
              ),
            ],
          ),
          child: Column(
            children: <Widget>[
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemCount: seats.length,
                itemBuilder: (_, int index) {
                  final Map<String, dynamic> seat = seats[index];
                  return Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF5FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        const Icon(
                          Icons.headset_mic,
                          color: Color(0xFF8B5CF6),
                        ),
                        Text(
                          'Seat ${seat['seat']}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        Text(
                          '${seat['name']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              ...requests.map((dynamic request) {
                if (request is! Map) {
                  return const SizedBox.shrink();
                }

                return ListTile(
                  title: Text(
                    'Call Join Request: ${request['name']}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        icon: const Icon(
                          Icons.check_circle,
                          color: Colors.greenAccent,
                        ),
                        onPressed: () {
                          if (store.isLiveMode) {
                            _showMessage(
                              'Accepting a call requires server verification.',
                            );
                            return;
                          }
                          final List<dynamic> current =
                              audioRoom['pendingCallRequests']
                                  as List<dynamic>;
                          current.remove(request);
                          _showMessage(
                            'TEST request accepted locally.',
                          );
                          store.refresh();
                        },
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.cancel,
                          color: Colors.redAccent,
                        ),
                        onPressed: () {
                          if (store.isLiveMode) return;
                          (audioRoom['pendingCallRequests']
                                  as List<dynamic>)
                              .remove(request);
                          store.refresh();
                        },
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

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
    final int nowDay = DateTime.now().day;
    final bool inPayoutWindow = nowDay >= 1 && nowDay <= 5;

    final int coins =
        (store.currentUser['coins'] as num?)?.toInt() ?? 0;
    final double walletBalance =
        (store.currentUser['walletBalance'] as num?)?.toDouble() ??
            0.0;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _luxuryCard(
          title: 'Wallet & 65% Streamer Earning',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFF3C4), Color(0xFFFFD978)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFD69A28)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.network(
                      'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/3d_icon_wallet.jpeg.png',
                      width: 34,
                      height: 34,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.monetization_on_rounded,
                        color: Color(0xFF8A570B),
                        size: 27,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text('$coins',
                        style: const TextStyle(
                          color: Color(0xFF49300C),
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        )),
                    const SizedBox(width: 7),
                    const Text('COINS',
                        style: TextStyle(
                          color: Color(0xFF80520D),
                          fontWeight: FontWeight.w900,
                          fontSize: 11,
                        )),
                  ],
                ),
              ),
              Text(
                'Streamer Wallet Balance: \$'
                '${walletBalance.toStringAsFixed(2)}',
              ),
              Text(
                inPayoutWindow
                    ? 'Payout Window Open (1–5)'
                    : 'Payout window: monthly, from day 1 to day 5.',
                style: const TextStyle(
                  color: Color(0xFF8B5CF6),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                store.isTestMode
                    ? 'TEST MODE: This balance is test-session data only.'
                    : 'LIVE MODE: Balance and payout must come from the verified server ledger.',
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.white60,
                ),
              ),
              if (store.isTestMode) ...<Widget>[
                const Divider(height: 20),
                const Text(
                  'Add test Coins for Gift System checks',
                  style: TextStyle(
                    color: Color(0xFF8B5CF6),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    OutlinedButton(
                      onPressed: () {
                        store.addTestCoins(1000);
                        _showMessage('1,000 test Coins added.');
                      },
                      child: const Text('+1,000 TEST'),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        store.addTestCoins(10000);
                        _showMessage('10,000 test Coins added.');
                      },
                      child: const Text('+10,000 TEST'),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        store.addTestCoins(200000);
                        _showMessage('200,000 test Coins added.');
                      },
                      child: const Text('+200,000 TEST'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        _luxuryCard(
          title: 'Earning Folder — Direct / Agency Registration',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              DropdownButtonFormField<String>(
                initialValue: kycCountry,
                items: const <String>[
                  'Pakistan',
                  'UAE',
                  'Saudi Arabia',
                  'India',
                  'Other',
                ].map((String country) {
                  return DropdownMenuItem<String>(
                    value: country,
                    child: Text(country),
                  );
                }).toList(),
                onChanged: (String? value) {
                  setState(() {
                    kycCountry = value ?? 'Pakistan';
                  });
                },
                decoration: const InputDecoration(
                  labelText: 'Country',
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'KYC document submission is handled through the secure verification service.',
              ),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  OutlinedButton(
                    onPressed: () => _showMessage(
                      'Secure document upload service is required.',
                    ),
                    child: Text(
                      kycFrontUploaded
                          ? 'Front ID ✓'
                          : 'Upload ID Front',
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => _showMessage(
                      'Secure document upload service is required.',
                    ),
                    child: Text(
                      kycBackUploaded
                          ? 'Back ID ✓'
                          : 'Upload ID Back',
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => _showMessage(
                      'Secure document upload service is required.',
                    ),
                    child: Text(
                      kycCardSelfieUploaded
                          ? 'Photo ✓'
                          : 'Upload Required Photo',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: payoutAccountCtrl,
                enabled: !registrationSubmitted,
                decoration: const InputDecoration(
                  labelText: 'Payout Account',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: agencyTrackCtrl,
                enabled: !registrationSubmitted,
                decoration: const InputDecoration(
                  labelText: 'Optional Agency / Track Number',
                ),
              ),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: registrationSubmitted
                    ? null
                    : () {
                        if (store.isLiveMode) {
                          _showMessage(
                            'KYC submission requires the secure server service.',
                          );
                          return;
                        }
                        if (payoutAccountCtrl.text.trim().isEmpty) {
                          _showMessage(
                            'Enter a payout account for this TEST form.',
                          );
                          return;
                        }
                        _showMessage(
                          'TEST form is not submitted to a real KYC service.',
                        );
                      },
                child: Text(
                  registrationSubmitted
                      ? 'Registration Submitted'
                      : 'Submit Registration',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSupportAiScreen() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        GestureDetector(
          onTap: () {
            setState(() => aiExpanded = !aiExpanded);
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF5FF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFF8B5CF6),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  mainAxisAlignment:
                      MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.smart_toy,
                          color: Color(0xFF8B5CF6),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          aiExpanded
                              ? 'ZOONL AI Assistant'
                              : 'AI Support (Tap to Open)',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    Icon(
                      aiExpanded
                          ? Icons.expand_less
                          : Icons.expand_more,
                    ),
                  ],
                ),
                if (aiExpanded) ...<Widget>[
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      const Text('Female Voice: '),
                      Switch(
                        value: femaleVoiceEnabled,
                        onChanged: (bool value) {
                          setState(() {
                            femaleVoiceEnabled = value;
                          });
                        },
                      ),
                    ],
                  ),
                  Text(
                    selectedAiAnswer,
                    style: const TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 10),
                  ...aiQuickPrompts.map(
                    (Map<String, String> item) {
                      return ListTile(
                        dense: true,
                        title: Text(item['q'] ?? ''),
                        trailing: const Icon(
                          Icons.volume_up,
                          size: 18,
                          color: Color(0xFF8B5CF6),
                        ),
                        onTap: () {
                          setState(() {
                            selectedAiAnswer = item['a'] ?? '';
                          });
                        },
                      );
                    },
                  ),
                  const Text(
                    'Voice playback requires voice-service integration.',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _luxuryCard(
          title: 'Support Team Contacts',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Support Email: ${store.supportEmail}'),
              Text('Support Contact: ${store.supportContact}'),
              Text(
                'Official Hosting Email: ${store.officialHostingEmail}',
              ),
              Text(
                'Official Hosting Contact: ${store.officialHostingContact}',
              ),
            ],
          ),
        ),
      ],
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

class _ShortVideoFeedCard extends StatefulWidget {
  final Map<String, dynamic> video;
  final Future<void> Function() onLike;

  const _ShortVideoFeedCard({
    required this.video,
    required this.onLike,
  });

  @override
  State<_ShortVideoFeedCard> createState() => _ShortVideoFeedCardState();
}

class _ShortVideoFeedCardState extends State<_ShortVideoFeedCard> {
  VideoPlayerController? _controller;
  Future<void>? _initializing;

  @override
  void initState() {
    super.initState();
    final url = (widget.video['video_url'] ?? '').toString();
    if (url.startsWith('http')) {
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      _controller = controller;
      _initializing = controller.initialize().then((_) async {
        await controller.setLooping(true);
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final controller = _controller;
    final avatar = (video['avatar_url'] ?? '').toString();
    final name = (video['display_name'] ?? 'ZOONL User').toString();
    final caption = (video['caption'] ?? '').toString();
    final zoonlId = (video['zoonl_id'] ?? '').toString();
    final likes = (video['likes_count'] as num?)?.toInt() ?? 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
              child: avatar.startsWith('http') ? null : const Icon(Icons.person),
            ),
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(zoonlId.isEmpty ? 'ZOONL LIVE' : 'ZOONL ID $zoonlId'),
          ),
          if (controller != null)
            FutureBuilder<void>(
              future: _initializing,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done ||
                    !controller.value.isInitialized) {
                  return const AspectRatio(
                    aspectRatio: 9 / 16,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return GestureDetector(
                  onTap: () async {
                    if (controller.value.isPlaying) {
                      await controller.pause();
                    } else {
                      await controller.play();
                    }
                    if (mounted) setState(() {});
                  },
                  child: AspectRatio(
                    aspectRatio: controller.value.aspectRatio,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        VideoPlayer(controller),
                        if (!controller.value.isPlaying)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: const BoxDecoration(
                              color: Color(0x88000000),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38),
                          ),
                      ],
                    ),
                  ),
                );
              },
            )
          else
            const AspectRatio(
              aspectRatio: 9 / 16,
              child: Center(child: Icon(Icons.video_library_outlined, size: 42)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 2),
            child: Text(caption, style: const TextStyle(fontSize: 13)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 10, 5),
            child: Row(
              children: [
                Text(
                  '${video['filter_name'] ?? 'Natural'} • ${video['duration_seconds'] ?? 0}s',
                  style: const TextStyle(fontSize: 10, color: Colors.black54),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: widget.onLike,
                  icon: Icon(
                    video['liked_by_me'] == true ? Icons.favorite : Icons.favorite_border,
                    color: Colors.pinkAccent,
                  ),
                  label: Text('$likes'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
