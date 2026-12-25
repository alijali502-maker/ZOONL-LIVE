
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_config.dart';
import 'core/backend.dart';
import 'core/zoonl_theme.dart';
import 'core/zoonl_brand_loader.dart';
import 'login_screen.dart';
import 'registration_completion_screen.dart';
import 'private_inbox_screen.dart';
import 'main.dart' as zoonl;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Backend.initialize(
    supabaseUrl: AppConfig.supabaseUrl,
    supabaseAnonKey: AppConfig.supabaseAnonKey,
  );

  runApp(const ZoonlEntryApp());
}

class ZoonlEntryApp extends StatelessWidget {
  const ZoonlEntryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: ZoonlTheme.dark,
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFFFFF7FC)),
          child ?? const SizedBox.shrink(),
        ],
      ),
      home: const ZoonlAuthGate(),
    );
  }
}

class ZoonlAuthGate extends StatefulWidget {
  const ZoonlAuthGate({super.key});

  @override
  State<ZoonlAuthGate> createState() => _ZoonlAuthGateState();
}

class _ZoonlAuthGateState extends State<ZoonlAuthGate> {
  bool _testMode = false;
  late final StreamSubscription<AuthState> _singleDeviceAuthSubscription;
  final Map<String, Future<Map<String, dynamic>?>> _profileLoads = {};

  void _enterLocalTestMode() {
    final store = zoonl.ZoonlStore.instance;
    store.currentUser = <String, dynamic>{
      'id': 'TEST-USER-001',
      'name': 'ZOONL TEST USER',
      'isOwner': false,
      'trustedRole': 'TEST USER',
      'isVerifiedStreamer': false,
      'level': 4,
      'coins': 50000,
      'diamonds': 1000,
      'sentCoins': 0,
      'walletBalance': 0.0,
      'vipTier': 'NONE',
      'isNewId': false,
      'friendListPublic': true,
      'linkedAccounts': <String>[],
      'payoutLocked': true,
      'registrationType': 'TEST',
      'approved': false,
      'isLive': false,
      'avatarUrl': null,
      'country': 'United Arab Emirates',
      'language': 'English',
      'bio': 'Local preview account. Not connected to Supabase.',
    };
    store.streamers.clear();
    store.shortVideos.clear();
    store.setAppMode(zoonl.ZoonlAppMode.test);
    if (mounted) setState(() => _testMode = true);
  }

  @override
  void initState() {
    super.initState();
    _singleDeviceAuthSubscription = Backend.authChanges.listen((state) {
      if (state.event == AuthChangeEvent.signedOut) {
        // Drop user-scoped futures so the next login always reloads fresh data.
        _profileLoads.clear();
        _ownerLoads.clear();
        _homeLoads.clear();
        if (mounted) setState(() {});
      } else if (state.event == AuthChangeEvent.signedIn && state.session != null) {
        // Revoke refresh tokens for every other device while preserving this session.
        Backend.client.auth.signOut(scope: SignOutScope.others).catchError((_) {});
      }
    });
  }

  @override
  void dispose() {
    _singleDeviceAuthSubscription.cancel();
    super.dispose();
  }

  final Map<String, Future<bool>> _ownerLoads = {};
  final Map<String, Future<_HomeData>> _homeLoads = {};

  Future<Map<String, dynamic>?> _profileFuture(String uid) =>
      _profileLoads.putIfAbsent(uid, () => _loadProfile(uid));

  Future<bool> _ownerFuture(String uid) =>
      _ownerLoads.putIfAbsent(uid, () => _loadOwnerStatus());

  Future<_HomeData> _homeFuture(String uid) =>
      _homeLoads.putIfAbsent(uid, () => _loadHomeData(uid));

  Widget _bootLoading() => const Scaffold(
    backgroundColor: Colors.transparent,
    body: Center(child: ZoonlBrandLoader(size: 48, label: 'PLEASE WAIT')),
  );

  @override
  Widget build(BuildContext context) {
    if (_testMode) return const zoonl.ZoonlMainShell();

    return StreamBuilder<AuthState>(
      stream: Backend.authChanges,
      builder: (context, snapshot) {
        final user = Backend.currentUser;

        if (user == null) {
          return LoginScreen(
            onAuthenticated: () {},
            onTestMode: _enterLocalTestMode,
            enableCountryDetection: false,
            enableRemoteLoginAssets: false,
          );
        }

        return FutureBuilder<Map<String, dynamic>?>(
          future: _profileFuture(user.id),
          builder: (context, profileSnapshot) {
            if (profileSnapshot.connectionState ==
                ConnectionState.waiting) {
              return _bootLoading();
            }

            if (profileSnapshot.hasError ||
                profileSnapshot.data == null) {
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          profileSnapshot.hasError
                              ? 'Profile setup failed: ${profileSnapshot.error}'
                              : 'Profile record नहीं मिली। कृपया दोबारा Login करें।',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: Backend.logout,
                          child: const Text('Log out'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final profile = profileSnapshot.data!;

            if (_needsRegistration(profile)) {
              return RegistrationCompletionScreen(
                user: user,
                initialProfile: profile,
                onComplete: () {
                  _profileLoads.remove(user.id);
                  if (mounted) setState(() {});
                },
              );
            }

            // Owner status is checked asynchronously by the trusted
            // Supabase function. Never grant Owner from a client-editable ID.
            return FutureBuilder<bool>(
              future: _ownerFuture(user.id),
              builder: (context, ownerSnapshot) {
                if (ownerSnapshot.connectionState == ConnectionState.waiting) {
                  return _bootLoading();
                }

                final bool isOwner = ownerSnapshot.data == true;

                // Owner's canonical ZOONL ID is 10001, but the Owner role
                // itself comes only from the trusted Supabase RPC.
                final String profileUserId =
                    (profile['username'] ?? '').toString().trim();
                final String userId = isOwner ? '10001' : profileUserId;

                if (userId.isEmpty) {
                  return Scaffold(
                    body: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('User ID is not assigned yet.'),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: Backend.logout,
                              child: const Text('Log out'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                return FutureBuilder<_HomeData>(
                  future: _homeFuture(user.id),
                  builder: (context, homeSnapshot) {
                    if (homeSnapshot.connectionState == ConnectionState.waiting) {
                      return _bootLoading();
                    }

                    final home = homeSnapshot.data ?? _HomeData.empty();
                    zoonl.ZoonlStore.instance.currentUser = {
                      'id': userId,
                      'name': (profile['display_name'] ?? '').toString(),
                      'isOwner': isOwner,
                      'trustedRole': isOwner ? 'OWNER' : 'USER',
                      'isVerifiedStreamer': profile['is_verified'] == true,
                      'level': profile['wealth_level'] ?? 1,
                      'coins': (home.wallet['coins'] as num?)?.toInt() ?? 0,
                      'diamonds': (home.wallet['diamonds'] as num?)?.toInt() ?? 0,
                      'sentCoins': 0,
                      'walletBalance': 0.0,
                      'vipTier': 'NONE',
                      'isNewId': false,
                      'trialExpiresAt': null,
                      'friendListPublic': true,
                      'linkedAccounts': (user.identities ?? const <UserIdentity>[])
                          .map((identity) => identity.provider ?? 'Email')
                          .toList(),
                      'payoutLocked': true,
                      'payoutMethod': '',
                      'payoutAccount': '',
                      'registrationType': 'USER',
                      'approved': false,
                      'isLive': false,
                      'offlineSince': null,
                      'avatarUrl': profile['avatar_url'],
                      'country': profile['country'],
                      'language': profile['language'],
                      'bio': profile['bio'],
                    };

                    zoonl.ZoonlStore.instance.setAppMode(zoonl.ZoonlAppMode.live);
                    zoonl.ZoonlStore.instance.streamers
                      ..clear()
                      ..addAll(home.rooms.map((room) => <String, dynamic>{
                        'roomId': room['id'],
                        'userId': room['owner_id'],
                        'name': room['room_name'] ?? 'ZOONL LIVE Host',
                        'mode': (room['room_type'] ?? 'VIDEO').toString().toUpperCase(),
                        'isLive': room['is_live'] == true,
                        'viewerCount': room['viewer_count'] ?? 0,
                        'posterUrl': room['poster_url'],
                        'receivedCoins': 0,
                        'giftersHistory': <dynamic>[],
                        'videoCallOpen': false,
                        'isPrivate': room['is_private'] == true,
                        'isLocked': room['is_locked'] == true,
                      }));

                    return const PrivateCallListener(child: zoonl.ZoonlMainShell());
                  },
                );

              },
            );
          },
        );
      },
    );
  }

  bool _needsRegistration(
    Map<String, dynamic> profile,
  ) {
    // Existing Owner account (canonical ZOONL ID 10001) is already registered.
    if ((profile['username']?.toString().trim() ?? '') == '10001') {
      return false;
    }

    // Existing users were backfilled as complete. New email/password and
    // Google accounts both start with registration_completed=false.
    // Do not infer onboarding from the provider: every new provider must
    // complete the same profile step after returning to the app.
    return profile['registration_completed'] != true;
  }

  Future<_HomeData> _loadHomeData(String authUserId) async {
    final results = await Future.wait<dynamic>([
      Backend.client.from('wallets').select('coins, diamonds')
          .eq('user_id', authUserId).maybeSingle().then<dynamic>((row) => row ?? <String, dynamic>{})
          .catchError((_) => <String, dynamic>{}),
      Backend.client.from('live_rooms')
          .select('id, owner_id, room_name, room_type, is_live, is_private, is_locked, viewer_count, poster_url')
          .eq('is_live', true).eq('is_private', false).eq('is_locked', false)
          .order('created_at', ascending: false)
          .then<dynamic>((rows) => rows)
          .catchError((_) => <Map<String, dynamic>>[]),
    ]);
    final wallet = Map<String, dynamic>.from(results[0] as Map);
    final rooms = (results[1] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    return _HomeData(wallet: wallet, rooms: rooms);
  }

  Future<bool> _loadOwnerStatus() async {
    try {
      final dynamic result =
          await Backend.client.rpc('is_zoonl_owner');
      return result == true;
    } catch (_) {
      // Fail closed: an RPC/schema error must never grant Owner.
      return false;
    }
  }

  static const String _profileColumns =
      'id, username, display_name, first_name, last_name, avatar_url, country, '
      'language, bio, is_verified, wealth_level, wealth_exp, talent_level, talent_exp, gender, date_of_birth, country_code, calling_code, registration_completed';

  String _newZoonlId() {
    // Numeric public ID only. This value never grants Owner/Admin access.
    return (Random.secure().nextInt(90000000) + 10000000).toString();
  }

  Future<Map<String, dynamic>?> _loadProfile(
    String authUserId,
  ) async {
    final client = Backend.client;

    final initial = await Future.wait<dynamic>([
      _ownerFuture(authUserId),
      client.from('profiles').select(_profileColumns)
          .eq('id', authUserId).maybeSingle(),
    ]);
    final trustedOwner = initial[0] == true;
    Map<String, dynamic>? profile = initial[1] == null
        ? null
        : Map<String, dynamic>.from(initial[1] as Map);

    // A profile trigger may not have created the row. Try creating only
    // this authenticated user's own profile, without changing DB policies.
    if (profile == null) {
      if (trustedOwner) {
        throw StateError('Owner profile row is missing.');
      }
      final String candidateId = _newZoonlId();
      final metadata = Backend.currentUser?.userMetadata ?? <String, dynamic>{};
      final metadataFirstName = metadata['first_name']?.toString().trim() ?? '';
      final metadataLastName = metadata['last_name']?.toString().trim() ?? '';
      final metadataName =
          (metadata['display_name'] ?? metadata['full_name'])?.toString() ??
              '$metadataFirstName $metadataLastName'.trim();
      final authCreatedAt =
          DateTime.tryParse(Backend.currentUser?.createdAt ?? '');
      final accountAgeMinutes = authCreatedAt == null
          ? null
          : DateTime.now()
              .toUtc()
              .difference(authCreatedAt.toUtc())
              .inMinutes
              .abs();
      final isNewAccount = accountAgeMinutes != null &&
          accountAgeMinutes <= 15;

      try {
        profile = await client
            .from('profiles')
            .insert({
              'id': authUserId,
              'username': candidateId,
              'display_name': metadataName,
              'first_name': metadataFirstName.isEmpty ? null : metadataFirstName,
              'last_name': metadataLastName.isEmpty ? null : metadataLastName,
              'registration_completed': !isNewAccount,
            })
            .select(_profileColumns)
            .maybeSingle();
      } on PostgrestException {
        // If an Auth trigger created the row at the same time, read it again.
        profile = await client
            .from('profiles')
            .select(_profileColumns)
            .eq('id', authUserId)
            .maybeSingle();

        if (profile == null) rethrow;
      }
    }

    if (profile == null) {
      throw StateError(
        'Profile row create/read failed. Check the profiles table policy.',
      );
    }

    // Keep the Owner's canonical public ID (10001) unchanged.
    if (trustedOwner) return profile;

    final existingId = profile['username']?.toString().trim() ?? '';
    if (existingId.isNotEmpty) return profile;

    // Existing accounts with an empty username receive a numeric ZOONL ID.
    // A unique-constraint collision is retried with another candidate.
    for (var attempt = 0; attempt < 8; attempt++) {
      final candidateId = _newZoonlId();

      try {
        final updated = await client
            .from('profiles')
            .update({'username': candidateId})
            .eq('id', authUserId)
            .select(_profileColumns)
            .maybeSingle();

        if (updated != null &&
            (updated['username']?.toString().trim().isNotEmpty ?? false)) {
          return updated;
        }

        throw StateError(
          'ZOONL ID update returned no profile row. Check profile update policy.',
        );
      } on PostgrestException catch (error) {
        if (error.code == '23505') continue;
        rethrow;
      }
    }

    throw StateError(
      'Unique ZOONL ID could not be assigned after several attempts.',
    );
  }
}

class _HomeData {
  final Map<String, dynamic> wallet;
  final List<Map<String, dynamic>> rooms;

  const _HomeData({required this.wallet, required this.rooms});

  factory _HomeData.empty() => const _HomeData(
    wallet: <String, dynamic>{},
    rooms: <Map<String, dynamic>>[],
  );
}
