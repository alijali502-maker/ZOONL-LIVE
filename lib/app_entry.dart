
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_config.dart';
import 'core/backend.dart';
import 'core/zoonl_theme.dart';
import 'login_screen.dart';
import 'registration_completion_screen.dart';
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
          Image.network(
            'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/avatars/file_00000000fe5081f8b538f52cf31bbadb.png',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) =>
                const ColoredBox(color: ZoonlTheme.background),
          ),
          const ColoredBox(color: Color(0x55000712)),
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
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Backend.authChanges,
      builder: (context, snapshot) {
        final user = Backend.currentUser;

        if (user == null) {
          return LoginScreen(
            onAuthenticated: () {},
          );
        }

        return FutureBuilder<Map<String, dynamic>?>(
          future: _loadProfile(user.id),
          builder: (context, profileSnapshot) {
            if (profileSnapshot.connectionState ==
                ConnectionState.waiting) {
              return const Scaffold(
                body: Center(
                  child: CircularProgressIndicator(),
                ),
              );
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

            if (_needsGoogleRegistration(user, profile)) {
              return RegistrationCompletionScreen(
                user: user,
                initialProfile: profile,
                onComplete: () {
                  if (mounted) setState(() {});
                },
              );
            }

            // Owner status is checked asynchronously by the trusted
            // Supabase function. Never grant Owner from a client-editable ID.
            return FutureBuilder<bool>(
              future: _loadOwnerStatus(),
              builder: (context, ownerSnapshot) {
                if (ownerSnapshot.connectionState == ConnectionState.waiting) {
                  return const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  );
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
                  future: _loadHomeData(user.id),
                  builder: (context, homeSnapshot) {
                    if (homeSnapshot.connectionState == ConnectionState.waiting) {
                      return const Scaffold(
                        body: Center(child: CircularProgressIndicator()),
                      );
                    }

                    final home = homeSnapshot.data ?? _HomeData.empty();
                    zoonl.ZoonlStore.instance.currentUser = {
                      'id': userId,
                      'name': (profile['display_name'] ?? '').toString(),
                      'isOwner': isOwner,
                      'trustedRole': isOwner ? 'OWNER' : 'USER',
                      'isVerifiedStreamer': profile['is_verified'] == true,
                      'level': profile['user_level'] ?? 1,
                      'coins': (home.wallet['coins'] as num?)?.toInt() ?? 0,
                      'diamonds': (home.wallet['diamonds'] as num?)?.toInt() ?? 0,
                      'sentCoins': 0,
                      'walletBalance': 0.0,
                      'vipTier': 'NONE',
                      'isNewId': false,
                      'trialExpiresAt': null,
                      'friendListPublic': true,
                      'linkedAccounts': ['Email Auth'],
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
                        'receivedCoins': 0,
                        'giftersHistory': <dynamic>[],
                        'videoCallOpen': false,
                        'isPrivate': room['is_private'] == true,
                        'isLocked': room['is_locked'] == true,
                      }));

                    return const zoonl.ZoonlMainShell();
                  },
                );

              },
            );
          },
        );
      },
    );
  }

  bool _needsGoogleRegistration(
    User user,
    Map<String, dynamic> profile,
  ) {
    final provider = user.appMetadata['provider']?.toString().toLowerCase();
    final hasGoogleIdentity = user.identities?.any(
          (identity) => identity.provider.toLowerCase() == 'google',
        ) ??
        false;
    if (provider != 'google' && !hasGoogleIdentity) return false;

    // Existing Owner account (canonical ZOONL ID 10001) is already registered.
    // Missing optional legacy profile fields must never send it through signup.
    if ((profile['username']?.toString().trim() ?? '') == '10001') {
      return false;
    }

    // Existing accounts were backfilled as complete in Supabase.
    // Newly created profiles default to registration_completed=false.
    if (profile['registration_completed'] == true) return false;

    final country = profile['country']?.toString().trim() ?? '';
    final dob = profile['date_of_birth']?.toString().trim() ?? '';
    final gender = profile['gender']?.toString().trim() ?? '';

    return country.isEmpty ||
        dob.isEmpty ||
        (gender != 'Male' && gender != 'Female');
  }

  Future<_HomeData> _loadHomeData(String authUserId) async {
    Map<String, dynamic> wallet = <String, dynamic>{};
    List<Map<String, dynamic>> rooms = <Map<String, dynamic>>[];

    try {
      wallet = await Backend.client
          .from('wallets')
          .select('coins, diamonds')
          .eq('user_id', authUserId)
          .maybeSingle() ?? <String, dynamic>{};
    } catch (_) {
      // Never invent balances when the wallet cannot be read.
    }

    try {
      final result = await Backend.client
          .from('live_rooms')
          .select('id, owner_id, room_name, room_type, is_live, is_private, is_locked, viewer_count')
          .eq('is_live', true)
          .eq('is_private', false)
          .eq('is_locked', false)
          .order('created_at', ascending: false);
      rooms = (result as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
    } catch (_) {
      rooms = <Map<String, dynamic>>[];
    }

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
      'id, username, display_name, avatar_url, country, '
      'language, bio, is_verified, user_level, gender, date_of_birth, calling_code, registration_completed';

  String _newZoonlId() {
    // Numeric public ID only. This value never grants Owner/Admin access.
    return (Random.secure().nextInt(90000000) + 10000000).toString();
  }

  Future<Map<String, dynamic>?> _loadProfile(
    String authUserId,
  ) async {
    final client = Backend.client;

    var trustedOwner = false;
    try {
      trustedOwner = await client.rpc('is_zoonl_owner') == true;
    } catch (_) {
      // Fail closed. A public ID never substitutes for the Owner RPC.
    }

    Map<String, dynamic>? profile = await client
        .from('profiles')
        .select(_profileColumns)
        .eq('id', authUserId)
        .maybeSingle();

    // A profile trigger may not have created the row. Try creating only
    // this authenticated user's own profile, without changing DB policies.
    if (profile == null) {
      if (trustedOwner) {
        throw StateError('Owner profile row is missing.');
      }
      final String candidateId = _newZoonlId();
      final metadataName =
          Backend.currentUser?.userMetadata?['display_name']?.toString() ??
              '';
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
