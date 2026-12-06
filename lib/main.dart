import 'dart:async';
import 'dart:math';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_entry.dart' as entry;
import 'core/app_config.dart';
import 'core/backend.dart';
import 'receiver_round_level_screen.dart';
import 'core/zoonl_theme.dart';
import 'profile_edit_screen.dart';
import 'feature_hub_screen.dart';
import 'settings_center_screen.dart';
import 'features/live_screen.dart';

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
        'color': const Color(0xFF4BC2B0),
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

class _ZoonlMainShellState extends State<ZoonlMainShell> {
  final ZoonlStore store = ZoonlStore.instance;

  int topTabIndex = 0;
  int bottomIndex = 0;

  @override
  void initState() {
    super.initState();
    store.checkTrialExpiryAndMoveToBackup();
    store.addListener(_onStoreChanged);
  }

  @override
  void dispose() {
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
                if (bottomIndex == 0) _buildTopSectionTabs(),
                Expanded(
                  child: ZoonlCompleteBody(
                    topTabIndex: topTabIndex,
                    bottomIndex: bottomIndex,
                    onSwitchToLive: () {
                      setState(() {
                        bottomIndex = 0;
                        topTabIndex = 1;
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
            Color(0xFF101923),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFD6B46A),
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
                color: Color(0xFFD6B46A),
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTopSectionTabs() {
    const List<String> labels = <String>[
      'Short Video',
      'Live',
      'PK',
      'Audio',
      'VIP Hub',
    ];

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: labels.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          final bool active = topTabIndex == index;
          return ChoiceChip(
            label: Text(labels[index]),
            selected: active,
            selectedColor: const Color(0xFF4BC2B0),
            backgroundColor: const Color(0xFF17232E),
            labelStyle: TextStyle(
              color: active
                  ? Colors.white
                  : const Color(0xFFD6B46A),
              fontWeight: FontWeight.bold,
            ),
            onSelected: (_) {
              setState(() => topTabIndex = index);
            },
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
          backgroundColor: const Color(0xFF17232E),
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
                      color: Color(0xFFD6B46A),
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
                            backgroundColor: Color(0xFF4BC2B0),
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
                              topTabIndex = 1;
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
              Color(0xFFD6B46A),
              Color(0xFF4BC2B0),
            ],
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black54,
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
      color: Colors.black87,
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF17232E),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFD6B46A),
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.auto_awesome,
                color: Color(0xFFD6B46A),
                size: 42,
              ),
              const SizedBox(height: 10),
              Text(
                welcome['title']?.toString() ??
                    'Welcome to ZOONL LIVE',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFD6B46A),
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
                  backgroundColor: const Color(0xFF4BC2B0),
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

  Widget _buildBottomBar() {
    return BottomAppBar(
      color: const Color(0xFF101923),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: <Widget>[
          IconButton(
            icon: const Icon(Icons.home_filled),
            onPressed: () => setState(() => bottomIndex = 0),
          ),
          IconButton(
            icon: const Icon(Icons.mail_outline),
            onPressed: () => setState(() => bottomIndex = 1),
          ),
          GestureDetector(
            onTap: _openCenterLiveStartSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: <Color>[
                    Color(0xFFD6B46A),
                    Color(0xFF4BC2B0),
                  ],
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Row(
                children: <Widget>[
                  Icon(
                    Icons.videocam,
                    color: Colors.black,
                    size: 20,
                  ),
                  SizedBox(width: 4),
                  Text(
                    'LIVE',
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.account_balance_wallet_outlined,
            ),
            onPressed: () => setState(() => bottomIndex = 2),
          ),
          IconButton(
            icon: const Icon(Icons.support_agent),
            onPressed: () => setState(() => bottomIndex = 3),
          ),
          IconButton(
            icon: const Icon(Icons.person_outline),
            onPressed: () => setState(() => bottomIndex = 4),
          ),
        ],
      ),
    );
  }

  void _openCenterLiveStartSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF101923),
      builder: (BuildContext sheetContext) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text(
                'Start Broadcast Mode',
                style: TextStyle(
                  color: Color(0xFFD6B46A),
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(
                  Icons.live_tv,
                  color: Color(0xFFD6B46A),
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
                  color: Color(0xFF4BC2B0),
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
  bool postingShort = false;
  final ImagePicker _shortVideoPicker = ImagePicker();
  XFile? _pendingShortVideo;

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
        return _buildLiveSection();
      case 2:
        return _buildPkSection();
      case 3:
        return _buildAudioSection();
      default:
        return _buildVipHubSection();
    }
  }

  Future<void> _pickAndPostShort() async {
    if (postingShort) return;
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      _showMessage('Please sign in before posting a video.');
      return;
    }
    if (!store.isLiveMode) {
      _showMessage('Short video upload is disabled in TEST mode.');
      return;
    }

    final picked = _pendingShortVideo ?? await _shortVideoPicker.pickVideo(
      source: ImageSource.gallery,
      maxDuration: const Duration(seconds: 60),
    );
    if (picked == null) return;

    setState(() => postingShort = true);
    String? uploadedPath;
    try {
      final controller = VideoPlayerController.file(File(picked.path));
      await controller.initialize();
      final durationSeconds = controller.value.duration.inSeconds;
      await controller.dispose();
      if (durationSeconds <= 0 || durationSeconds > 60) {
        throw Exception('Video must be between 1 and 60 seconds.');
      }

      final extension = picked.path.toLowerCase().endsWith('.webm')
          ? 'webm'
          : picked.path.toLowerCase().endsWith('.mov')
              ? 'mov'
              : 'mp4';
      uploadedPath = '${user.id}/${DateTime.now().microsecondsSinceEpoch}.$extension';
      final storage = Supabase.instance.client.storage.from('zoonl-shorts');
      await storage.upload(
        uploadedPath,
        File(picked.path),
        fileOptions: FileOptions(
          contentType: extension == 'webm'
              ? 'video/webm'
              : extension == 'mov'
                  ? 'video/quicktime'
                  : 'video/mp4',
          upsert: false,
        ),
      );
      final videoUrl = storage.getPublicUrl(uploadedPath);
      final caption = shortCaptionCtrl.text.trim();
      final row = await Supabase.instance.client
          .from('short_videos')
          .insert({
            'user_id': user.id,
            'storage_path': uploadedPath,
            'video_url': videoUrl,
            'caption': caption,
            'filter_name': selectedVideoFilter,
            'duration_seconds': durationSeconds,
            'is_public': true,
            'is_filter_baked': false,
          })
          .select('id,user_id,video_url,caption,filter_name,likes_count,created_at')
          .single();

      store.shortVideos.insert(0, {
        'id': row['id'],
        'author': store.currentUser['name'] ?? 'ZOONL User',
        'authorId': user.id,
        'caption': row['caption'],
        'filter': row['filter_name'],
        'likes': row['likes_count'],
        'videoUrl': row['video_url'],
        'mode': 'LIVE',
      });
      _pendingShortVideo = null;
      shortCaptionCtrl.clear();
      store.refresh();
      _showMessage('Your Short Video was uploaded.');
    } catch (error) {
      if (uploadedPath != null) {
        try {
          await Supabase.instance.client.storage
              .from('zoonl-shorts').remove([uploadedPath]);
        } catch (_) {}
      }
      _showMessage('Video upload failed: $error');
    } finally {
      if (mounted) setState(() => postingShort = false);
    }
  }

  Widget _buildShortVideoSection() {
    const List<String> filters = <String>[
      'VIP Velvet Glow',
      'Golden Rose LUT',
      'Neon Cyber',
      'Soft Porcelain',
    ];

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _luxuryCard(
          title: 'Short Video Studio (Filter • Record • Post)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 8,
                children: filters.map((String filter) {
                  return ChoiceChip(
                    label: Text(filter),
                    selected: selectedVideoFilter == filter,
                    onSelected: (_) {
                      setState(() {
                        selectedVideoFilter = filter;
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: shortCaptionCtrl,
                decoration: const InputDecoration(
                  hintText: 'Video caption...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  ElevatedButton.icon(
                    onPressed: postingShort
                        ? null
                        : () async {
                            final picked = await _shortVideoPicker.pickVideo(
                              source: ImageSource.camera,
                              maxDuration: const Duration(seconds: 60),
                            );
                            if (picked == null || !mounted) return;
                            setState(() => _pendingShortVideo = picked);
                            _showMessage('Video captured. Add a caption and tap Post Short.');
                          },
                    icon: const Icon(Icons.videocam),
                    label: const Text('Capture Video'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: postingShort ? null : _pickAndPostShort,
                      icon: const Icon(Icons.cloud_upload),
                      label: Text(postingShort ? 'Uploading…' : (_pendingShortVideo == null ? 'Choose & Post Short' : 'Post Short')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (store.shortVideos.isEmpty)
          _emptyState(
            'No short videos yet',
            'Uploaded videos will appear here.',
          ),
        ...store.shortVideos.map((Map<String, dynamic> video) {
          return _luxuryCard(
            title:
                '${video['author']} • Filter: ${video['filter']}',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Expanded(child: Text('${video['caption']}')),
                TextButton.icon(
                  onPressed: () {
                    if (store.isLiveMode) {
                      _showMessage(
                        'Likes require the production backend.',
                      );
                      return;
                    }
                    video['likes'] =
                        ((video['likes'] as num?)?.toInt() ?? 0) + 1;
                    store.refresh();
                  },
                  icon: const Icon(
                    Icons.favorite,
                    color: Colors.pinkAccent,
                  ),
                  label: Text('${video['likes']}'),
                ),
              ],
            ),
          );
        }),
      ],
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
                  color: Color(0xFFD6B46A),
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
                        color: const Color(0xFF1D2B37),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFD6B46A),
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
                          color: const Color(0xFF101923),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFF4BC2B0),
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
                  color: Color(0xFFD6B46A),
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
            color: Color(0xFFD6B46A),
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
                color: Color(0xFFD6B46A),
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
                      color: const Color(0xFF1D2B37),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFD6B46A),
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
                  color: Color(0xFFD6B46A),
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
                      color: const Color(0xFF1D2B37),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        const Icon(
                          Icons.headset_mic,
                          color: Color(0xFFD6B46A),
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
    final String? userId = Backend.currentUserId;
    if (userId == null) {
      return _emptyState('Sign in required', 'Sign in to view your personal items and rewards.');
    }

    final Future<List<dynamic>> bagFuture = Future.wait<dynamic>(<Future<dynamic>>[
      Backend.client.from('profile_frame_inventory').select().eq('user_id', userId).order('acquired_at', ascending: false),
      Backend.client.from('user_frames').select().eq('user_id', userId).order('created_at', ascending: false),
      Backend.client.from('profile_frame_equipped').select('effect_id').eq('user_id', userId).maybeSingle(),
      Backend.client.from('user_prime_memberships').select().eq('user_id', userId).order('started_at', ascending: false),
      Backend.client.from('prime_tiers').select().eq('is_active', true).order('id'),
      Backend.client.from('wealth_levels').select('level,tier_bracket,tier_name,title,required_exp,unlocked_perk,frame_name,chat_ribbon_theme,is_milestone').order('level'),
    ]);

    return FutureBuilder<List<dynamic>>(
      future: bagFuture,
      builder: (BuildContext context, AsyncSnapshot<List<dynamic>> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return _emptyState(
            'Your bag could not load',
            'Your saved frames, VIP membership and level rewards are kept on your account. Please retry in a moment.',
          );
        }

        final List<Map<String, dynamic>> profileFrames =
            (snapshot.data![0] as List).cast<Map<String, dynamic>>();
        final List<Map<String, dynamic>> userFrames =
            (snapshot.data![1] as List).cast<Map<String, dynamic>>();
        final Map<String, dynamic>? equippedRow =
            snapshot.data![2] as Map<String, dynamic>?;
        final List<Map<String, dynamic>> memberships =
            (snapshot.data![3] as List).cast<Map<String, dynamic>>();
        final List<Map<String, dynamic>> primeTiers =
            (snapshot.data![4] as List).cast<Map<String, dynamic>>();
        final List<Map<String, dynamic>> levels =
            (snapshot.data![5] as List).cast<Map<String, dynamic>>();
        final String equippedEffect = (equippedRow?['effect_id'] ?? '').toString();

        Map<String, dynamic>? tierFor(Object? id) {
          for (final Map<String, dynamic> tier in primeTiers) {
            if (tier['id'].toString() == id.toString()) return tier;
          }
          return null;
        }

        return ListView(
          padding: const EdgeInsets.all(12),
          children: <Widget>[
            _luxuryCard(
              title: 'MY BAG • PERSONAL INVENTORY',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('${profileFrames.length + userFrames.length} saved frame items',
                      style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 10),
                  if (profileFrames.isEmpty && userFrames.isEmpty)
                    const Text('Your bag is ready. Frames and rewards you earn will appear here.')
                  else ...<Widget>[
                    ...profileFrames.map((Map<String, dynamic> item) {
                      final String effectId = (item['effect_id'] ?? '').toString();
                      final bool equipped = effectId.isNotEmpty && effectId == equippedEffect;
                      final String expiry = (item['expires_at'] ?? '').toString();
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(equipped ? Icons.check_circle : Icons.auto_awesome,
                            color: const Color(0xFFD6B46A)),
                        title: Text('Profile Frame • ${effectId.isEmpty ? 'Uncatalogued item' : effectId.substring(0, effectId.length > 8 ? 8 : effectId.length)}'),
                        subtitle: Text('Received: ${item['acquired_from'] ?? 'Account reward'} • ${expiry.isEmpty ? 'No expiry recorded' : 'Expires: ${expiry.split('T').first}'}'),
                        trailing: Text(equipped ? 'EQUIPPED' : 'OWNED',
                            style: const TextStyle(fontSize: 10, color: Color(0xFFD6B46A))),
                      );
                    }),
                    ...userFrames.map((Map<String, dynamic> item) {
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(item['is_equipped'] == true ? Icons.check_circle : Icons.workspace_premium,
                            color: const Color(0xFFD6B46A)),
                        title: Text('Level Frame • ${item['frame_level'] ?? '—'}'),
                        subtitle: Text('Received: ${item['acquired_via'] ?? 'Level reward'}'),
                        trailing: Text(item['is_equipped'] == true ? 'EQUIPPED' : 'OWNED',
                            style: const TextStyle(fontSize: 10, color: Color(0xFFD6B46A))),
                      );
                    }),
                  ],
                ],
              ),
            ),
            _luxuryCard(
              title: 'VIP / PRIME MEMBERSHIP',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (memberships.isEmpty)
                    const Text('No active or previous VIP membership is recorded on this account.')
                  else ...memberships.map((Map<String, dynamic> membership) {
                    final Map<String, dynamic>? tier = tierFor(membership['prime_tier_id']);
                    final String expiry = (membership['expires_at'] ?? '').toString();
                    final bool active = membership['is_active'] == true &&
                        (expiry.isEmpty || DateTime.tryParse(expiry)?.isAfter(DateTime.now()) == true);
                    final Object? benefits = tier?['benefits'];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.workspace_premium, color: Color(0xFFD6B46A)),
                      title: Text((tier?['tier_name'] ?? 'VIP Membership').toString()),
                      subtitle: Text('Duration: ${tier?['duration_days'] ?? '—'} days • ${benefits is Map ? benefits.values.join(' • ') : 'Benefits are configured by ZOONL'}'),
                      trailing: Text(active ? 'ACTIVE' : 'EXPIRED',
                          style: TextStyle(fontSize: 10, color: active ? Colors.greenAccent : Colors.white54)),
                    );
                  }),
                  if (primeTiers.isNotEmpty) ...<Widget>[
                    const Divider(),
                    const Text('Available membership tiers', style: TextStyle(color: Color(0xFFD6B46A))),
                    ...primeTiers.map((Map<String, dynamic> tier) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text((tier['tier_name'] ?? 'VIP').toString()),
                      subtitle: Text('${tier['duration_days'] ?? '—'} days • ${tier['coin_price'] ?? '—'} coins'),
                    )),
                  ],
                ],
              ),
            ),
            _luxuryCard(
              title: 'WEALTH LEVELS • 1 TO 100',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('${levels.length} configured levels • level rewards and chat benefits',
                      style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 8),
                  for (int start = 1; start <= 100; start += 10)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text('Levels $start–${(start + 9).clamp(1, 100)}'),
                      subtitle: Text('${levels.where((Map<String, dynamic> level) {
                        final int number = (level['level'] as num?)?.toInt() ?? 0;
                        return number >= start && number < start + 10;
                      }).length} level records'),
                      children: levels.where((Map<String, dynamic> level) {
                        final int number = (level['level'] as num?)?.toInt() ?? 0;
                        return number >= start && number < start + 10;
                      }).map((Map<String, dynamic> level) {
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(left: 12),
                          title: Text('Level ${level['level']} • ${level['title'] ?? level['tier_name'] ?? 'Wealth level'}'),
                          subtitle: Text('Required EXP: ${level['required_exp'] ?? '—'} • Frame: ${level['frame_name'] ?? '—'}\nPerk: ${level['unlocked_perk'] ?? '—'} • Chat: ${level['chat_ribbon_theme'] ?? 'Default'}'),
                          trailing: level['is_milestone'] == true
                              ? const Icon(Icons.stars, color: Color(0xFFD6B46A))
                              : const Icon(Icons.chevron_right),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
            _luxuryCard(
              title: 'PRIVATE ROOMS',
              child: Column(
                children: store.privateRooms.map((Map<String, dynamic> room) {
                  return ListTile(
                    leading: const Icon(Icons.lock, color: Color(0xFFD6B46A)),
                    title: Text('Private Room ${room['roomId']}'),
                    subtitle: const Text('Room access is verified by the server.'),
                  );
                }).toList(),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildInboxScreen() {
    if (store.inboxMessages.isEmpty) {
      return _emptyState(
        'Inbox is empty',
        'New messages and room invitations will appear here.',
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: store.inboxMessages.map(
        (Map<String, dynamic> message) {
          return _luxuryCard(
            title:
                'From: ${message['from']} (ID: ${message['fromId']})',
            child: Row(
              children: <Widget>[
                Expanded(child: Text('${message['text']}')),
                if (message['privateKey'] != null)
                  ElevatedButton(
                    onPressed: widget.onSwitchToLive,
                    child: const Text('Open Room'),
                  ),
              ],
            ),
          );
        },
      ).toList(),
    );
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
              Text('Coins: $coins'),
              Text(
                'Streamer Wallet Balance: \$'
                '${walletBalance.toStringAsFixed(2)}',
              ),
              Text(
                inPayoutWindow
                    ? 'Payout Window Open (1–5)'
                    : 'Payout window: monthly, from day 1 to day 5.',
                style: const TextStyle(
                  color: Color(0xFFD6B46A),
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
                    color: Color(0xFFD6B46A),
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
              color: const Color(0xFF1D2B37),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFFD6B46A),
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
                          color: Color(0xFFD6B46A),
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
                          color: Color(0xFFD6B46A),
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
    final bool isLive = store.currentUser['isLive'] == true;
    final String displayName =
        (store.currentUser['name'] ?? 'ZOONL User').toString();
    final String userId = (store.currentUser['id'] ?? '').toString();
    final String country =
        (store.currentUser['country'] ?? 'Not set').toString();
    final String bio = (store.currentUser['bio'] ?? '').toString();
    final String avatarUrl =
        (store.currentUser['avatarUrl'] ?? '').toString();

    Future<void> openProfileEditor() async {
      final bool? saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => const ProfileEditScreen(),
        ),
      );
      if (saved == true && mounted) {
        _showMessage('Profile saved. Reopen this page to refresh account details.');
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: <Widget>[
        _luxuryCard(
          title: 'MY ZOONL PROFILE',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  CircleAvatar(
                    radius: 38,
                    backgroundColor: const Color(0xFF293B49),
                    backgroundImage: avatarUrl.startsWith('http')
                        ? NetworkImage(avatarUrl)
                        : null,
                    child: avatarUrl.startsWith('http')
                        ? null
                        : const Icon(Icons.person, size: 38, color: Color(0xFFD6B46A)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          displayName,
                          style: const TextStyle(
                            color: Color(0xFFD6B46A),
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('User ID: ${userId.isEmpty ? 'Not assigned' : userId}'),
                        Text(
                          isLive ? 'LIVE NOW' : 'OFFLINE',
                          style: TextStyle(
                            color: isLive ? Colors.greenAccent : Colors.white60,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit profile',
                    onPressed: openProfileEditor,
                    icon: const Icon(Icons.edit, color: Color(0xFFD6B46A)),
                  ),
                ],
              ),
              const Divider(height: 24),
              _profileInfoRow(Icons.workspace_premium, 'User Level (1–100)',
                  '${store.currentUser['level'] ?? 1}  •  VIP ${store.currentUser['vipTier'] ?? 'NONE'}'),
              _buildRoundLevelProfileTile(),
              _profileInfoRow(Icons.flag_outlined, 'Country', country),
              _profileInfoRow(Icons.info_outline, 'Bio',
                  bio.isEmpty ? 'Add a short introduction' : bio),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: openProfileEditor,
                  icon: const Icon(Icons.manage_accounts),
                  label: const Text('EDIT PROFILE'),
                ),
              ),
            ],
          ),
        ),
        _luxuryCard(
          title: 'ACCOUNT & PRIVACY SETTINGS',
          child: Column(
            children: <Widget>[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline, color: Color(0xFFD6B46A)),
                title: const Text('Profile information'),
                subtitle: const Text('Photo, display name, country and bio'),
                trailing: const Icon(Icons.chevron_right),
                onTap: openProfileEditor,
              ),
              const Divider(height: 1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Friend list visibility'),
                subtitle: const Text('Choose whether your friend list is public'),
                value: store.currentUser['friendListPublic'] == true,
                onChanged: (bool value) {
                  if (store.isLiveMode) {
                    _showMessage('Privacy changes need verified server support.');
                    return;
                  }
                  store.currentUser['friendListPublic'] = value;
                  store.refresh();
                },
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.link, color: Color(0xFFD6B46A)),
                title: const Text('Linked accounts'),
                subtitle: Text(
                  (store.currentUser['linkedAccounts'] as List<dynamic>? ??
                          <dynamic>[])
                      .join(', ')
                      .isEmpty
                      ? 'Email / phone / social accounts'
                      : (store.currentUser['linkedAccounts'] as List<dynamic>).join(', '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _showMessage(
                  'Account linking is managed through secure authentication settings.',
                ),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.security, color: Color(0xFFD6B46A)),
                title: const Text('Settings Center'),
                subtitle: const Text('Account, privacy, notifications and appearance'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsCenterScreen(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<Map<String, dynamic>> _loadRoundLevelProfileData() async {
    final userId = Backend.currentUserId;
    if (userId == null) return <String, dynamic>{};

    final profile = await Backend.client
        .from('profiles')
        .select('talent_exp, talent_level')
        .eq('id', userId)
        .maybeSingle();
    final roundLevel = (profile?['talent_level'] as num?)?.toInt() ?? 1;
    final tier = await Backend.client
        .from('talent_tiers')
        .select('name, shape, pill_color, gradient_from, gradient_to, rim_color')
        .lte('min_level', roundLevel)
        .gte('max_level', roundLevel)
        .maybeSingle();

    return <String, dynamic>{
      'profile': profile ?? <String, dynamic>{},
      'tier': tier ?? <String, dynamic>{},
    };
  }

  Color _roundLevelColor(dynamic raw, Color fallback) {
    final value = raw?.toString().trim() ?? '';
    if (!value.startsWith('#') || value.length != 7) return fallback;
    try {
      return Color(0xFF000000 | int.parse(value.substring(1), radix: 16));
    } catch (_) {
      return fallback;
    }
  }

  IconData _roundLevelIcon(String shape) {
    if (shape == 'heart') return Icons.favorite_rounded;
    if (shape == 'diamond') return Icons.diamond_rounded;
    return Icons.workspace_premium_rounded;
  }

  Widget _buildRoundLevelProfileTile() {
    if (Backend.currentUserId == null) return const SizedBox.shrink();

    return FutureBuilder<Map<String, dynamic>>(
      future: _loadRoundLevelProfileData(),
      builder: (context, snapshot) {
        final data = snapshot.data ?? <String, dynamic>{};
        final profile = data['profile'] is Map
            ? Map<String, dynamic>.from(data['profile'] as Map)
            : <String, dynamic>{};
        final tier = data['tier'] is Map
            ? Map<String, dynamic>.from(data['tier'] as Map)
            : <String, dynamic>{};
        final roundLevel =
            (profile['talent_level'] as num?)?.toInt() ?? 1;
        final roundExp =
            (profile['talent_exp'] as num?)?.toInt() ?? 0;
        final gradientStart = _roundLevelColor(
          tier['gradient_from'],
          const Color(0xFFFB7185),
        );
        final gradientEnd = _roundLevelColor(
          tier['gradient_to'],
          const Color(0xFFE11D48),
        );
        final rim = _roundLevelColor(
          tier['rim_color'],
          const Color(0xFFFDE047),
        );
        final pill = _roundLevelColor(
          tier['pill_color'],
          const Color(0xFFC81E4E),
        );

        return Container(
          margin: const EdgeInsets.only(top: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF17232E),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: const Color(0x66D6B46A)),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            leading: Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [gradientStart, gradientEnd],
                ),
                border: Border.all(color: rim, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: pill.withValues(alpha: .36),
                    blurRadius: 9,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(
                _roundLevelIcon((tier['shape'] ?? 'heart').toString()),
                color: Colors.white,
                size: 22,
                shadows: const [
                  Shadow(color: Color(0x88000000), blurRadius: 4, offset: Offset(1, 2)),
                ],
              ),
            ),
            title: const Text(
              'Receiver Round Level (1–50)',
              style: TextStyle(
                color: Color(0xFFFFA6B6),
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
            subtitle: Text(
              snapshot.connectionState == ConnectionState.waiting
                  ? 'Loading Supabase level…'
                  : snapshot.hasError
                      ? 'Round level data unavailable'
                      : 'Round Lv.$roundLevel  •  Received Gift EXP: $roundExp',
              style: const TextStyle(color: Colors.white70, fontSize: 10),
            ),
            trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFFD6B46A)),
            onTap: snapshot.hasError
                ? null
                : () async {
                    await Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const ReceiverRoundLevelScreen(),
                      ),
                    );
                    if (mounted) setState(() {});
                  },
          ),
        );
      },
    );
  }

  Widget _profileInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: const Color(0xFFD6B46A)),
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
        color: const Color(0xFF17232E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF354653),
        ),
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
                    color: Color(0xFFD6B46A),
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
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