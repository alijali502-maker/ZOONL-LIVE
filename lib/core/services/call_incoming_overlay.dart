import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../private_inbox_screen.dart';
import 'call_tone_player.dart';

class CallIncomingOverlay extends StatefulWidget {
  final Widget child;

  const CallIncomingOverlay({super.key, required this.child});

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  @override
  State<CallIncomingOverlay> createState() => _CallIncomingOverlayState();
}

class _CallIncomingOverlayState extends State<CallIncomingOverlay>
    with WidgetsBindingObserver {
  final SupabaseClient _db = Supabase.instance.client;
  final Set<String> _handledCallIds = <String>{};
  RealtimeChannel? _channel;
  StreamSubscription<AuthState>? _authSubscription;
  String? _boundUserId;
  bool _showingIncoming = false;
  bool _callScreenOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bindUser(_db.auth.currentUser?.id);
    _authSubscription = _db.auth.onAuthStateChange.listen((state) {
      _bindUser(state.session?.user.id ?? _db.auth.currentUser?.id);
    });
  }

  Future<void> _bindUser(String? userId) async {
    if (_boundUserId == userId) return;
    _boundUserId = userId;
    final old = _channel;
    _channel = null;
    if (old != null) await _db.removeChannel(old);
    _handledCallIds.clear();
    if (userId == null) return;

    _channel = _db.channel('zoonl-global-calls-$userId')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'private_call_requests',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'callee_id',
          value: userId,
        ),
        callback: (payload) {
          final call = Map<String, dynamic>.from(payload.newRecord);
          if (call['call_status'] == 'ringing') {
            unawaited(_handleIncoming(call));
          }
        },
      )
      ..subscribe();

    unawaited(_loadPendingCalls(userId));
  }

  Future<void> _loadPendingCalls(String userId) async {
    try {
      final rows = await _db
          .from('private_call_requests')
          .select('id,caller_id,callee_id,call_status,call_type,created_at')
          .eq('callee_id', userId)
          .eq('call_status', 'ringing')
          .order('created_at', ascending: false)
          .limit(3);
      for (final row in rows) {
        unawaited(_handleIncoming(Map<String, dynamic>.from(row)));
      }
    } catch (_) {
      // A missed realtime connection is retried when the app resumes.
    }
  }

  Future<void> _handleIncoming(Map<String, dynamic> call) async {
    final callId = call['id']?.toString() ?? '';
    if (callId.isEmpty || !_handledCallIds.add(callId) || !mounted) {
      return;
    }
    if (_showingIncoming || _callScreenOpen) {
      try {
        await _db.rpc('zoonl_respond_private_call', params: {
          'p_call_id': callId,
          'p_accept': false,
        });
      } catch (_) {}
      return;
    }

    final createdAt = DateTime.tryParse(call['created_at']?.toString() ?? '');
    if (createdAt == null ||
        DateTime.now().toUtc().difference(createdAt.toUtc()).inSeconds > 45) {
      try {
        await _db.rpc('zoonl_respond_private_call', params: {
          'p_call_id': callId,
          'p_accept': false,
        });
      } catch (_) {}
      return;
    }

    _showingIncoming = true;
    final callerId = call['caller_id']?.toString() ?? '';
    final callType = call['call_type']?.toString() == 'video' ? 'video' : 'audio';
    var callerName = 'ZOONL User';
    String? callerAvatar;
    var callerZoonlId = '';

    try {
      final profile = await _db
          .from('profiles')
          .select('display_name,username,avatar_url')
          .eq('id', callerId)
          .maybeSingle();
      callerName = (profile?['display_name'] ?? 'ZOONL User').toString();
      callerAvatar = profile?['avatar_url']?.toString();
      callerZoonlId = (profile?['username'] ?? '').toString();
    } catch (_) {}

    var navContext = CallIncomingOverlay.navigatorKey.currentContext;
    if (navContext == null) {
      _handledCallIds.remove(callId);
      _showingIncoming = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_handleIncoming(call));
      });
      return;
    }
    if (!mounted) {
      _showingIncoming = false;
      return;
    }

    var answer = false;
    RealtimeChannel? incomingChannel;
    Timer? ringTimeout;
    await CallTonePlayer.instance.playIncoming();
    try {
      incomingChannel = _db.channel('private-call-incoming-$callId')
        ..onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'private_call_requests',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: callId,
          ),
          callback: (payload) {
            final status = payload.newRecord['call_status']?.toString() ?? '';
            if (status == 'missed' || status == 'cancelled' || status == 'ended') {
              unawaited(CallIncomingOverlay.navigatorKey.currentState?.maybePop<void>().then<void>((_) {}));
            }
          },
        )
        ..subscribe();
      ringTimeout = Timer(const Duration(seconds: 45), () {
        unawaited(CallIncomingOverlay.navigatorKey.currentState?.maybePop());
      });
      answer = await showDialog<bool>(
            context: navContext,
            barrierDismissible: false,
            builder: (dialogContext) => PopScope(
              canPop: false,
              child: Dialog(
                backgroundColor: const Color(0xFFF9F3FF),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 94,
                        height: 94,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF9A6DD0),
                            width: 3,
                          ),
                        ),
                        child: CircleAvatar(
                          radius: 44,
                          backgroundImage: callerAvatar != null &&
                                  callerAvatar.startsWith('http')
                              ? NetworkImage(callerAvatar)
                              : null,
                          child: callerAvatar == null ||
                                  !callerAvatar.startsWith('http')
                              ? const Icon(Icons.person, size: 48)
                              : null,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        callerName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF38264F),
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if (callerZoonlId.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'ZOONL ID: $callerZoonlId',
                          style: const TextStyle(color: Color(0xFF76658B)),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Text(
                        callType == 'video'
                            ? 'Incoming video call'
                            : 'Incoming audio call',
                        style: const TextStyle(
                          color: Color(0xFF6B4B8A),
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Column(
                            children: [
                              IconButton.filled(
                                style: IconButton.styleFrom(
                                  backgroundColor: const Color(0xFFE64F67),
                                  fixedSize: const Size(62, 62),
                                ),
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(false),
                                icon: const Icon(Icons.call_end, size: 30),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Decline',
                                style: TextStyle(color: Color(0xFF5B496B)),
                              ),
                            ],
                          ),
                          Column(
                            children: [
                              IconButton.filled(
                                style: IconButton.styleFrom(
                                  backgroundColor: const Color(0xFF28A879),
                                  fixedSize: const Size(62, 62),
                                ),
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(true),
                                icon: Icon(
                                  callType == 'video' ? Icons.videocam : Icons.call,
                                  size: 30,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Answer',
                                style: TextStyle(color: Color(0xFF5B496B)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ) ??
          false;
    } finally {
      ringTimeout?.cancel();
      if (incomingChannel != null) await _db.removeChannel(incomingChannel);
      await CallTonePlayer.instance.stop();
    }

    if (!mounted) {
      _showingIncoming = false;
      return;
    }

    try {
      final result = await _db.rpc('zoonl_respond_private_call', params: {
        'p_call_id': callId,
        'p_accept': answer,
      });
      final response = Map<String, dynamic>.from(result as Map);
      final status = response['call_status']?.toString() ?? '';
      if (answer && status == 'accepted') {
        _callScreenOpen = true;
        await CallIncomingOverlay.navigatorKey.currentState?.push(
          MaterialPageRoute<void>(
            builder: (_) => PrivateCallScreen(
              callId: callId,
              peerName: callerName,
              peerAvatar: callerAvatar,
              callType: callType,
            ),
          ),
        );
        _callScreenOpen = false;
      } else if (answer && status == 'busy_hosting') {
        final context = CallIncomingOverlay.navigatorKey.currentContext;
        if (context != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Call not connected because you are hosting live.')),
          );
        }
      } else if (answer && status == 'missed') {
        final context = CallIncomingOverlay.navigatorKey.currentContext;
        if (context != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Caller is no longer reachable.')),
          );
        }
      }
    } catch (_) {
      final context = CallIncomingOverlay.navigatorKey.currentContext;
      if (context != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This call could not be answered.')),
        );
      }
    } finally {
      _showingIncoming = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _boundUserId != null) {
      unawaited(_loadPendingCalls(_boundUserId!));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    if (_channel != null) _db.removeChannel(_channel!);
    unawaited(CallTonePlayer.instance.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
