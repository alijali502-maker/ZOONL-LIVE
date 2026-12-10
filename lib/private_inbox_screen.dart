import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';
import 'package:livekit_client/livekit_client.dart' show Room, RoomOptions, VideoTrack, VideoTrackRenderer;
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/services/call_tone_player.dart';
import 'agency_host_portals_screen.dart';
import 'host_verification_screen.dart';

class InboxScreen extends StatefulWidget {
  final VoidCallback? onOpenLive;
  const InboxScreen({super.key, this.onOpenLive});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  final TextEditingController _search = TextEditingController();
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _notifications = [];
  bool _loading = true;
  String? _error;
  bool _showNotifications = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _load();
    final uid = _db.auth.currentUser?.id;
    if (uid != null) {
      _channel = _db.channel('inbox-$uid')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'private_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'receiver_id',
            value: uid,
          ),
          callback: (_) => _load(silent: true),
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'user_notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: uid,
          ),
          callback: (_) => _load(silent: true),
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'user_presence',
          callback: (_) => _load(silent: true),
        )
        ..subscribe();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    if (_channel != null) _db.removeChannel(_channel!);
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) {
      if (mounted) setState(() { _loading = false; _error = 'Please sign in to view your Inbox.'; });
      return;
    }
    if (!silent && mounted) setState(() { _loading = true; _error = null; });
    try {
      final messages = await _db.from('private_messages')
          .select('id,sender_id,receiver_id,message,message_type,media_path,created_at,is_read,delivered_at,read_at')
          .or('sender_id.eq.$uid,receiver_id.eq.$uid')
          .order('created_at', ascending: false)
          .limit(250);
      final notifications = await _db.from('user_notifications')
          .select('id,title,body,notification_type,related_id,is_read,created_at')
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(100);

      final ids = <String>{};
      for (final raw in messages as List) {
        final m = Map<String, dynamic>.from(raw);
        final other = m['sender_id'] == uid ? m['receiver_id'] : m['sender_id'];
        if (other != null) ids.add(other.toString());
      }
      final profiles = ids.isEmpty ? <dynamic>[] : await _db.from('profiles')
          .select('id,display_name,username,avatar_url,is_verified')
          .inFilter('id', ids.toList());
      final publicProfiles = ids.isEmpty ? <dynamic>[] : await _db.from('user_public_profiles')
          .select('user_id,zoonl_id,display_name,username,avatar_url,last_seen_at,is_verified')
          .inFilter('user_id', ids.toList());

      final profileMap = <String, Map<String, dynamic>>{};
      for (final p in profiles) {
        profileMap[p['id'].toString()] = Map<String, dynamic>.from(p);
      }
      final publicMap = <String, Map<String, dynamic>>{};
      for (final p in publicProfiles) {
        publicMap[p['user_id'].toString()] = Map<String, dynamic>.from(p);
      }
      final grouped = <String, Map<String, dynamic>>{};
      for (final raw in messages as List) {
        final m = Map<String, dynamic>.from(raw);
        final other = (m['sender_id'] == uid ? m['receiver_id'] : m['sender_id']).toString();
        if (grouped.containsKey(other)) continue;
        final p = profileMap[other] ?? {};
        final pp = publicMap[other] ?? {};
        final lastSeen = DateTime.tryParse((pp['last_seen_at'] ?? '').toString());
        final isOnline = lastSeen != null &&
            DateTime.now().toUtc().difference(lastSeen.toUtc()) <
                const Duration(seconds: 90);
        final unread = (messages as List).where((x) =>
          x['sender_id'] == other && x['receiver_id'] == uid && x['is_read'] != true).length;
        grouped[other] = {
          ...m,
          'other_id': other,
          'display_name': pp['display_name'] ?? p['display_name'] ?? pp['username'] ?? p['username'] ?? 'ZOONL User',
          'avatar_url': pp['avatar_url'] ?? p['avatar_url'],
          'zoonl_id': pp['zoonl_id'] ?? 'ID pending',
          'is_online': isOnline,
          'last_seen_at': pp['last_seen_at'],
          'unread_count': unread,
        };
      }
      if (!mounted) return;
      setState(() {
        _rows = grouped.values.toList();
        _notifications = (notifications as List).map((e) => Map<String, dynamic>.from(e)).toList();
        _loading = false;
        _error = null;
      });
      final unreadIds = (messages as List)
          .where((m) => m['receiver_id'] == uid && m['is_read'] != true)
          .map((m) => m['id']).toList();
      if (unreadIds.isNotEmpty) {
        await _db.from('private_messages').update({
          'delivered_at': DateTime.now().toUtc().toIso8601String(),
        }).inFilter('id', unreadIds).eq('receiver_id', uid);
      }
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = 'Inbox could not load. Check your connection and refresh.'; });
    }
  }

  Future<void> _startByZoonlId() async {
    final id = _search.text.trim();
    if (id.isEmpty) return;
    try {
      final rows = await _db.from('user_public_profiles')
          .select('user_id,zoonl_id,display_name,avatar_url')
          .eq('zoonl_id', id).limit(1);
      if (rows.isEmpty) {
        _notice('No user found with that ZOONL ID.');
        return;
      }
      final p = Map<String, dynamic>.from(rows.first);
      if (p['user_id'] == _db.auth.currentUser?.id) {
        _notice('This is your own account.');
        return;
      }
      if (!mounted) return;
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PrivateChatScreen(
          peerId: p['user_id'].toString(),
          peerName: (p['display_name'] ?? 'ZOONL User').toString(),
          peerAvatar: p['avatar_url']?.toString(),
          peerZoonlId: (p['zoonl_id'] ?? 'ID').toString(),
        ),
      )).then((_) => _load(silent: true));
      _search.clear();
    } catch (_) {
      _notice('Could not find this user right now.');
    }
  }

  Future<void> _openNotification(Map<String, dynamic> n) async {
    try {
      await _db.from('user_notifications').update({'is_read': true}).eq('id', n['id']);
    } catch (_) {}
    if (!mounted) return;
    final type = (n['notification_type'] ?? '').toString();
    if (type.contains('host')) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const HostVerificationScreen(),
      ));
    } else if (type.contains('agency')) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const OfficialAgencyPortalScreen(),
      ));
    } else {
      _notice((n['body'] ?? n['title'] ?? 'Notification').toString());
    }
    _load(silent: true);
  }

  void _notice(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _preview(Map<String, dynamic> m) {
    final type = (m['message_type'] ?? 'text').toString();
    if (type == 'image') return 'Photo';
    if (type == 'video') return 'Video';
    if (type == 'audio') return 'Voice note';
    return (m['message'] ?? '').toString();
  }

  @override
  Widget build(BuildContext context) {
    final unread = _notifications.where((n) => n['is_read'] != true).length;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          children: [
            Row(children: [
              const Expanded(child: Text('INBOX', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: Colors.white))),
              IconButton(onPressed: _load, icon: const Icon(Icons.refresh, color: Colors.white)),
              IconButton(onPressed: () => setState(() => _showNotifications = !_showNotifications),
                icon: Stack(clipBehavior: Clip.none, children: [
                  const Icon(Icons.notifications_active_outlined, color: Colors.white),
                  if (unread > 0) Positioned(right: -7, top: -6, child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                    child: Text('$unread', style: const TextStyle(color: Colors.white, fontSize: 9)),
                  )),
                ])),
            ]),
            TextField(
              controller: _search,
              style: const TextStyle(color: Colors.white),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _startByZoonlId(),
              decoration: InputDecoration(
                hintText: 'Start a chat with ZOONL ID',
                hintStyle: const TextStyle(color: Colors.white54),
                prefixIcon: const Icon(Icons.search, color: Colors.white70),
                suffixIcon: IconButton(onPressed: _startByZoonlId, icon: const Icon(Icons.arrow_forward, color: Colors.white)),
                filled: true, fillColor: const Color(0x553D5364),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            if (_showNotifications) ...[
              const Text('NOTIFICATIONS', style: TextStyle(color: Color(0xFFFFD98A), fontWeight: FontWeight.w900)),
              for (final n in _notifications)
                Card(
                  color: const Color(0xFF263746),
                  child: ListTile(
                    leading: Icon((n['is_read'] == true) ? Icons.notifications_none : Icons.notifications_active, color: const Color(0xFFFFD98A)),
                    title: Text((n['title'] ?? 'Notification').toString(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    subtitle: Text((n['body'] ?? '').toString(), style: const TextStyle(color: Colors.white70)),
                    onTap: () => _openNotification(n),
                  ),
                ),
              const Divider(color: Colors.white24),
            ],
            const Text('CHATS', style: TextStyle(color: Color(0xFFFFD98A), fontWeight: FontWeight.w900)),
            if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (_error != null) ListTile(title: Text(_error!, style: const TextStyle(color: Colors.white)), trailing: TextButton(onPressed: _load, child: const Text('Retry'))),
            if (!_loading && _rows.isEmpty && _error == null)
              const Padding(padding: EdgeInsets.all(30), child: Text('No conversations yet. Search a ZOONL ID above or open a user profile to start a message.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70))),
            for (final row in _rows)
              Card(
                color: const Color(0xCC263746),
                child: ListTile(
                  leading: Stack(children: [
                    CircleAvatar(radius: 25, backgroundImage: (row['avatar_url'] is String && (row['avatar_url'] as String).startsWith('http')) ? NetworkImage(row['avatar_url']) : null,
                      child: row['avatar_url'] == null ? const Icon(Icons.person, color: Colors.white) : null),
                    if (row['is_online'] == true) Positioned(right: 0,bottom: 0,child: Container(width: 12,height: 12,decoration: BoxDecoration(color: Colors.greenAccent,shape: BoxShape.circle,border: Border.all(color: Colors.white,width: 1.5)))),
                  ]),
                  title: Text((row['display_name'] ?? 'ZOONL User').toString(), style: const TextStyle(color: Colors.white,fontWeight: FontWeight.w800)),
                  subtitle: Text('ID: ${row['zoonl_id']}  •  ${row['is_online'] == true ? 'Online' : 'Offline'}\n${_preview(row)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)),
                  isThreeLine: true,
                  trailing: (row['unread_count'] as int? ?? 0) > 0 ? CircleAvatar(radius: 12,backgroundColor: Colors.red,child: Text('${row['unread_count']}',style: const TextStyle(color: Colors.white,fontSize: 11))) : const Icon(Icons.chevron_right,color: Colors.white70),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PrivateChatScreen(
                    peerId: row['other_id'].toString(),
                    peerName: row['display_name'].toString(),
                    peerAvatar: row['avatar_url']?.toString(),
                    peerZoonlId: row['zoonl_id'].toString(),
                  ))).then((_) => _load(silent: true)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class PrivateChatScreen extends StatefulWidget {
  final String peerId;
  final String peerName;
  final String? peerAvatar;
  final String peerZoonlId;
  const PrivateChatScreen({super.key, required this.peerId, required this.peerName, this.peerAvatar, required this.peerZoonlId});

  @override
  State<PrivateChatScreen> createState() => _PrivateChatScreenState();
}

class _PrivateChatScreenState extends State<PrivateChatScreen> with SingleTickerProviderStateMixin {
  final SupabaseClient _db = Supabase.instance.client;
  final TextEditingController _text = TextEditingController();
  final ScrollController _scroll = ScrollController();
  List<Map<String, dynamic>> _messages = [];
  bool _sending = false;
  bool _online = false;
  bool _recording = false;
  DateTime? _recordStarted;
  late final AnimationController _waveController;
  String? _myAvatarUrl;
  bool _callInProgress = false;
  String? _activeCallId;
  String _callLabel = 'Calling…';
  final AudioRecorder _recorder = AudioRecorder();
  final ImagePicker _picker = ImagePicker();
  final Map<String, String> _mediaUrls = {};
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    _load();
    _loadPresence();
    _loadMyAvatar();
    final myId = _db.auth.currentUser?.id;
    _channel = _db.channel('chat-$myId-${widget.peerId}')
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'private_messages',
        callback: (_) => _load(silent: true))
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'user_presence',
        callback: (_) => _loadPresence())
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'private_call_requests',
        callback: (_) => _load(silent: true))
      ..subscribe();
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    _recorder.dispose();
    _waveController.dispose();
    final activeCallId = _activeCallId;
    if (activeCallId != null) {
      unawaited(_db.rpc('zoonl_finish_private_call', params: {
        'p_call_id': activeCallId,
        'p_final_status': 'cancelled',
      }));
    }
    unawaited(CallTonePlayer.instance.stop());
    if (_channel != null) _db.removeChannel(_channel!);
    super.dispose();
  }

  Future<void> _loadMyAvatar() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final row = await _db.from('profiles').select('avatar_url').eq('id', uid).maybeSingle();
      if (mounted) setState(() => _myAvatarUrl = row?['avatar_url']?.toString());
    } catch (_) {}
  }

  void _startRingtone() {
    unawaited(CallTonePlayer.instance.playRingback());
  }

  void _stopRingtone() {
    unawaited(CallTonePlayer.instance.stop());
  }

  Future<void> _loadPresence() async {
    try {
      final p = await _db.from('user_public_profiles')
          .select('last_seen_at')
          .eq('user_id', widget.peerId)
          .maybeSingle();
      final lastSeen = DateTime.tryParse((p?['last_seen_at'] ?? '').toString());
      final online = lastSeen != null &&
          DateTime.now().toUtc().difference(lastSeen.toUtc()) <
              const Duration(seconds: 90);
      if (mounted) setState(() => _online = online);
    } catch (_) {}
  }

  Future<void> _load({bool silent = false}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final rows = await _db.from('private_messages').select('id,sender_id,receiver_id,message,message_type,media_path,media_mime_type,media_duration_ms,created_at,is_read,delivered_at,read_at')
        .or('and(sender_id.eq.$uid,receiver_id.eq.${widget.peerId}),and(sender_id.eq.${widget.peerId},receiver_id.eq.$uid)')
        .order('created_at');
      final callRows = await _db.from('private_call_requests')
          .select('id,caller_id,callee_id,call_status,call_type,created_at')
          .or('and(caller_id.eq.$uid,callee_id.eq.${widget.peerId}),and(caller_id.eq.${widget.peerId},callee_id.eq.$uid)')
          .order('created_at', ascending: false)
          .limit(50);
      if (!mounted) return;
      final loaded = (rows as List).map((e) => Map<String,dynamic>.from(e)).toList();
      for (final rawCall in callRows as List) {
        final call = Map<String, dynamic>.from(rawCall);
        final callType = call['call_type']?.toString() == 'video' ? 'Video' : 'Audio';
        loaded.add({
          'id': 'call-${call['id']}',
          'sender_id': call['caller_id'],
          'receiver_id': call['callee_id'],
          'message': '${callType} call',
          'message_type': 'call',
          'call_status': call['call_status'],
          'call_type': call['call_type'],
          'created_at': call['created_at'],
        });
      }
      loaded.sort((a, b) => DateTime.parse(a['created_at'].toString())
          .compareTo(DateTime.parse(b['created_at'].toString())));
      for (final m in loaded) {
        final path = m['media_path']?.toString();
        final id = m['id']?.toString();
        if (path != null && path.isNotEmpty && id != null && !_mediaUrls.containsKey(id)) {
          try {
            _mediaUrls[id] = await _db.storage.from('private-chat-media').createSignedUrl(path, 3600);
          } catch (_) {}
        }
      }
      if (!mounted) return;
      setState(() => _messages = loaded);
      final unread = _messages.where((m) => m['receiver_id'] == uid && m['is_read'] != true).map((m) => m['id']).toList();
      if (unread.isNotEmpty) {
        await _db.from('private_messages').update({'is_read': true,'read_at':DateTime.now().toUtc().toIso8601String()}).inFilter('id',unread).eq('receiver_id',uid);
      }
      if (!silent && _scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    } catch (_) {}
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    final uid = _db.auth.currentUser?.id;
    if (uid == null || text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _db.from('private_messages').insert({'sender_id':uid,'receiver_id':widget.peerId,'message':text,'message_type':'text'});
      _text.clear();
      await _load(silent: true);
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent,duration:const Duration(milliseconds:180),curve:Curves.easeOut);
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message.contains('PRIVACY') ? 'This user does not accept messages from you.' : 'Message could not be sent. Check the recipient privacy setting.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Message could not be sent.')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _startCall(String type) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null || _callInProgress) return;

    final outgoingStatus = ValueNotifier<String>(
      'Calling ${widget.peerName}…',
    );
    final cancelSignal = Completer<void>();
    var cancelRequested = false;
    var completedNormally = false;
    var outgoingRouteOpen = true;
    RealtimeChannel? callChannel;
    String? callId;

    if (mounted) {
      setState(() {
        _callInProgress = true;
        _activeCallId = null;
        _callLabel = 'Calling ${widget.peerName}…';
      });
    }

    final outgoingRoute = Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _OutgoingCallScreen(
          peerName: widget.peerName,
          peerAvatar: widget.peerAvatar,
          peerZoonlId: widget.peerZoonlId,
          callType: type,
          status: outgoingStatus,
          onCancel: () {
            cancelRequested = true;
            if (!cancelSignal.isCompleted) cancelSignal.complete();
            final activeId = callId;
            if (activeId != null) {
              unawaited(_db.rpc('zoonl_finish_private_call', params: {
                'p_call_id': activeId,
                'p_final_status': 'cancelled',
              }));
            }
          },
        ),
      ),
    ).then((_) {
      outgoingRouteOpen = false;
      if (!cancelRequested && !completedNormally) {
        cancelRequested = true;
        if (!cancelSignal.isCompleted) cancelSignal.complete();
        final activeId = callId;
        if (activeId != null) {
          unawaited(_db.rpc('zoonl_finish_private_call', params: {
            'p_call_id': activeId,
            'p_final_status': 'cancelled',
          }));
        }
      }
    });

    void setCallStatus(String value) {
      outgoingStatus.value = value;
      if (mounted) setState(() => _callLabel = value);
    }

    Future<void> closeOutgoingRoute() async {
      if (outgoingRouteOpen && mounted) {
        Navigator.of(context).pop();
      }
      await outgoingRoute;
    }

    Future<void> showFinalStatus(String value) async {
      setCallStatus(value);
      await Future.any<void>([
        Future<void>.delayed(const Duration(seconds: 2)),
        cancelSignal.future,
      ]);
    }

    try {
      final request = _db.rpc('zoonl_start_private_call', params: {
        'p_callee_id': widget.peerId,
        'p_call_type': type,
      });
      dynamic response;
      try {
        response = await request.timeout(const Duration(seconds: 5));
      } on TimeoutException {
        setCallStatus('Network unavailable. Call ended.');
        // If the server finishes creating the request late, close it instead
        // of leaving a stale ringing call behind.
        unawaited(request.then((lateResponse) async {
          final late = Map<String, dynamic>.from(lateResponse as Map);
          final lateId = late['call_id']?.toString();
          if (lateId != null && lateId.isNotEmpty) {
            await _db.rpc('zoonl_finish_private_call', params: {
              'p_call_id': lateId,
              'p_final_status': cancelRequested ? 'cancelled' : 'missed',
            });
          }
        }).catchError((_) {}));
        await showFinalStatus('Network unavailable. Call ended.');
        return;
      }

      final started = Map<String, dynamic>.from(response as Map);
      callId = started['call_id']?.toString();
      final initialStatus = started['call_status']?.toString() ?? '';

      if (cancelRequested) {
        if (callId != null && callId!.isNotEmpty) {
          await _db.rpc('zoonl_finish_private_call', params: {
            'p_call_id': callId,
            'p_final_status': 'cancelled',
          });
        }
        return;
      }

      if (callId != null && callId!.isNotEmpty && mounted) {
        setState(() => _activeCallId = callId);
      }

      if (initialStatus != 'ringing' || callId == null || callId!.isEmpty) {
        final message = switch (initialStatus) {
          'unreachable' => 'User unreachable',
          'busy_hosting' => 'Your friend is already hosting',
          'busy' => 'User is busy on another call',
          _ => 'Call could not start',
        };
        await showFinalStatus(message);
        return;
      }

      setCallStatus('Ringing ${widget.peerName}…');
      _startRingtone();

      final completer = Completer<String>();
      callChannel = _db.channel('private-call-wait-$callId')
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
            if (!completer.isCompleted && status != 'ringing') {
              completer.complete(status);
            }
          },
        )
        ..subscribe();

      try {
        final initial = await _db
            .from('private_call_requests')
            .select('call_status')
            .eq('id', callId!)
            .single();
        final status = initial['call_status']?.toString() ?? '';
        if (status != 'ringing' && !completer.isCompleted) {
          completer.complete(status);
        }
      } catch (_) {}

      final status = await Future.any<String>([
        completer.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () => 'timeout',
        ),
        cancelSignal.future.then((_) => 'cancelled'),
      ]);

      _stopRingtone();
      if (callChannel != null) {
        await _db.removeChannel(callChannel!);
        callChannel = null;
      }

      if (status == 'accepted' && mounted && !cancelRequested) {
        completedNormally = true;
        setCallStatus('Connected. Opening call…');
        await closeOutgoingRoute();
        if (mounted) {
          await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => PrivateCallScreen(
              callId: callId!,
              peerName: widget.peerName,
              peerAvatar: widget.peerAvatar,
              callType: type,
            ),
          ));
        }
        return;
      }

      if (status == 'timeout') {
        try {
          await _db.rpc('zoonl_finish_private_call', params: {
            'p_call_id': callId,
            'p_final_status': 'missed',
          });
        } catch (_) {}
        await showFinalStatus('No answer. Call ended.');
      } else if (status == 'rejected') {
        await showFinalStatus('Call declined');
      } else if (status == 'cancelled') {
        await showFinalStatus('Call cancelled');
      } else if (status == 'missed') {
        await showFinalStatus('No answer. Call missed.');
      } else if (status == 'busy_hosting') {
        await showFinalStatus('Your friend is already hosting');
      } else if (status == 'busy') {
        await showFinalStatus('User is busy on another call');
      } else if (status == 'unreachable') {
        await showFinalStatus('User unreachable');
      } else if (status == 'ended') {
        await showFinalStatus('Call ended');
      }
    } on PostgrestException catch (e) {
      _stopRingtone();
      final message = e.message.contains('FRIENDS_ONLY')
          ? 'Audio and video calls are available to friends only.'
          : e.message.contains('CALL_BLOCKED')
              ? 'Calls are unavailable for this account.'
              : 'Call could not start. Check your connection.';
      await showFinalStatus(message);
    } catch (_) {
      _stopRingtone();
      await showFinalStatus('Network unavailable. Call ended.');
    } finally {
      _stopRingtone();
      if (callChannel != null) await _db.removeChannel(callChannel!);
      if (outgoingRouteOpen && mounted) await closeOutgoingRoute();
      if (mounted) {
        setState(() {
          _callInProgress = false;
          _activeCallId = null;
        });
      }
      outgoingStatus.dispose();
    }
  }

  Future<void> _cancelOutgoingCall() async {
    final id = _activeCallId;
    if (id != null) {
      try {
        await _db.rpc('zoonl_finish_private_call', params: {
          'p_call_id': id,
          'p_final_status': 'cancelled',
        });
      } catch (_) {}
    }
    _stopRingtone();
    if (mounted) setState(() { _callInProgress = false; _activeCallId = null; });
  }

  Future<void> _sendPickedMedia(bool video) async {
    final file = video ? await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 3))
        : await _picker.pickImage(source: ImageSource.gallery, imageQuality: 88, maxWidth: 2000);
    if (file == null) return;
    await _uploadAndSend(file, video ? 'video' : 'image');
  }

  Future<void> _uploadAndSend(XFile file, String type, {int? durationMs}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null || _sending) return;
    setState(() => _sending = true);
    String? path;
    try {
      final ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : (type == 'video' ? 'mp4' : 'jpg');
      final safeExt = RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : (type == 'video' ? 'mp4' : type == 'audio' ? 'm4a' : 'jpg');
      final mime = type == 'video' ? 'video/mp4' : type == 'audio' ? 'audio/mp4' : safeExt == 'png' ? 'image/png' : safeExt == 'webp' ? 'image/webp' : 'image/jpeg';
      path = '$uid/${widget.peerId}/${DateTime.now().microsecondsSinceEpoch}.$safeExt';
      await _db.storage.from('private-chat-media').upload(path, File(file.path),
        fileOptions: FileOptions(contentType: mime, upsert: false));
      await _db.from('private_messages').insert({
        'sender_id': uid, 'receiver_id': widget.peerId,
        'message': type == 'audio' ? 'Voice note' : type == 'video' ? 'Video' : 'Photo',
        'message_type': type, 'media_path': path, 'media_mime_type': mime,
        if (durationMs != null) 'media_duration_ms': durationMs,
      });
      await _load(silent: true);
    } catch (_) {
      if (path != null) {
        try { await _db.storage.from('private-chat-media').remove([path]); } catch (_) {}
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Upload failed. Check the file and recipient privacy settings.')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleVoiceNote() async {
    if (_recording) {
      final path = await _recorder.stop();
      final started = _recordStarted;
      _waveController.stop();
      if (mounted) setState(() { _recording = false; _recordStarted = null; });
      if (path != null) {
        final duration = started == null ? null : DateTime.now().difference(started).inMilliseconds;
        await _uploadAndSend(XFile(path, name: 'voice_note.m4a'), 'audio', durationMs: duration);
      }
      return;
    }
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Microphone permission is required for voice notes.')));
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/zoonl_voice_${DateTime.now().microsecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 96000, sampleRate: 44100), path: path);
      _waveController.repeat();
      if (mounted) setState(() { _recording = true; _recordStarted = DateTime.now(); });
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Voice recording could not start on this device.')));
    }
  }

  Future<void> _showAttachmentOptions() async {
    showModalBottomSheet<void>(context: context, builder: (ctx) => SafeArea(child: Wrap(children: [
      ListTile(leading: const Icon(Icons.photo), title: const Text('Send photo'), onTap: () { Navigator.pop(ctx); _sendPickedMedia(false); }),
      ListTile(leading: const Icon(Icons.video_library), title: const Text('Send video'), onTap: () { Navigator.pop(ctx); _sendPickedMedia(true); }),
    ])));
  }

  Widget _mediaContent(Map<String, dynamic> message) {
    final type = (message['message_type'] ?? 'text').toString();
    final url = _mediaUrls[message['id']?.toString()];
    if (type == 'call') {
      final status = (message['call_status'] ?? '').toString();
      final callType = message['call_type'] == 'video' ? 'Video' : 'Audio';
      final mine = message['sender_id'] == _db.auth.currentUser?.id;
      final label = switch (status) {
        'ringing' => mine ? 'Outgoing call' : 'Incoming call',
        'accepted' => 'Connected',
        'ended' => 'Call ended',
        'rejected' => 'Call declined',
        'missed' => 'Missed call',
        'cancelled' => 'Call cancelled',
        'unreachable' => 'User unreachable',
        'busy_hosting' => 'Friend was hosting',
        'busy' => 'User busy',
        _ => 'Call',
      };
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(message['call_type'] == 'video' ? Icons.videocam : Icons.call, color: const Color(0xFF7254A4)),
        const SizedBox(width: 8),
        Flexible(child: Text('$callType call • $label', style: const TextStyle(color: Color(0xFF403652), fontWeight: FontWeight.w700))),
      ]);
    }
    if (url == null) return Text(type == 'audio' ? 'Voice note' : type == 'video' ? 'Video' : type == 'image' ? 'Photo' : (message['message'] ?? '').toString(), style: const TextStyle(color: Color(0xFF403652)));
    if (type == 'image') return ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(url, width: 220, fit: BoxFit.cover));
    if (type == 'video') return SizedBox(width: 230, child: _ChatVideo(url: url));
    if (type == 'audio') return _ChatAudio(url: url);
    return Text((message['message'] ?? '').toString(), style: const TextStyle(color: Colors.white));
  }

  @override
  Widget build(BuildContext context) {
    final uid = _db.auth.currentUser?.id;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFFEDE7FF),
        foregroundColor: const Color(0xFF382C58),
        title: Row(
          children: [
            CircleAvatar(
              backgroundImage: widget.peerAvatar == null ? null : NetworkImage(widget.peerAvatar!),
              child: widget.peerAvatar == null ? const Icon(Icons.person) : null,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.peerName, style: const TextStyle(fontSize: 15)),
                  Text(
                    'ID: ${widget.peerZoonlId} • ${_online ? "Online" : "Offline"}',
                    style: const TextStyle(fontSize: 10, color: Color(0xFF7A6A8D)),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Audio call (friends only)',
            onPressed: () => _startCall('audio'),
            icon: const Icon(Icons.call),
          ),
          IconButton(
            tooltip: 'Video call (friends only)',
            onPressed: () => _startCall('video'),
            icon: const Icon(Icons.videocam),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFF0F6), Color(0xFFE8F7FF), Color(0xFFF0E9FF), Color(0xFFFFF4E8)])),
        child: Column(
        children: [
          if (_callInProgress)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 2),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFBCEFEA), Color(0xFFE8D7FF), Color(0xFFFFDCE8)]), borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x334B8DB0), blurRadius: 12, offset: Offset(0, 4))]),
              child: Row(children: [
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF6E4BA5))),
                const SizedBox(width: 10),
                Expanded(child: Text(_callLabel, style: const TextStyle(color: Color(0xFF403652), fontWeight: FontWeight.w700))),
                TextButton(onPressed: _cancelOutgoingCall, child: const Text('CANCEL')),
              ]),
            ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                final mine = message['sender_id'] == uid;
                final avatar = mine ? _myAvatarUrl : widget.peerAvatar;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (!mine) ...[
                        CircleAvatar(radius: 13, backgroundColor: const Color(0xFFDCCFF5), backgroundImage: avatar == null || avatar.isEmpty ? null : NetworkImage(avatar), child: avatar == null || avatar.isEmpty ? const Icon(Icons.person, size: 15, color: Color(0xFF66517E)) : null),
                        const SizedBox(width: 7),
                      ],
                      Flexible(child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .70),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: mine ? const [Color(0xFFD9F8F1), Color(0xFFDCEBFF)] : const [Color(0xFFFFE3EF), Color(0xFFFFF0D9)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                          borderRadius: BorderRadius.circular(17),
                          border: Border.all(color: mine ? const Color(0xFF9ADFD4) : const Color(0xFFF0C6D8)),
                          boxShadow: const [BoxShadow(color: Color(0x1F725D91), blurRadius: 8, offset: Offset(0, 3))],
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          _mediaContent(message),
                          if (mine) Text(message['read_at'] != null ? 'Read' : message['delivered_at'] != null ? 'Delivered' : 'Sent', style: const TextStyle(color: Color(0xFF766B86), fontSize: 9)),
                        ]),
                      )),
                      if (mine) ...[
                        const SizedBox(width: 7),
                        CircleAvatar(radius: 13, backgroundColor: const Color(0xFFDCCFF5), backgroundImage: avatar == null || avatar.isEmpty ? null : NetworkImage(avatar), child: avatar == null || avatar.isEmpty ? const Icon(Icons.person, size: 15, color: Color(0xFF66517E)) : null),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _sending ? null : _showAttachmentOptions,
                    tooltip: 'Attach photo or video',
                    icon: const Icon(Icons.attach_file, color: Color(0xFF7254A4)),
                  ),
                  Expanded(
                    child: _recording
                        ? Container(
                            height: 50,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(color: const Color(0xFFFFF0F4), borderRadius: BorderRadius.circular(24), border: Border.all(color: const Color(0xFFFF9AAE))),
                            child: AnimatedBuilder(
                              animation: _waveController,
                              builder: (context, _) => Row(children: [
                                const Icon(Icons.fiber_manual_record, color: Color(0xFFE94F73), size: 12),
                                const SizedBox(width: 7),
                                const Text('Recording', style: TextStyle(color: Color(0xFF75405B), fontWeight: FontWeight.w800, fontSize: 12)),
                                const SizedBox(width: 8),
                                Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, crossAxisAlignment: CrossAxisAlignment.center, children: List.generate(22, (i) {
                                  final wave = math.sin((_waveController.value * math.pi * 2) + i * .62).abs();
                                  return Container(width: 3, height: 5 + wave * 22, decoration: BoxDecoration(color: const Color(0xFFE45D87), borderRadius: BorderRadius.circular(4)));
                                }))),
                                const SizedBox(width: 7),
                                Text(_recordStarted == null ? '0s' : '\u0024{DateTime.now().difference(_recordStarted!).inSeconds}s', style: const TextStyle(color: Color(0xFF75405B), fontSize: 11, fontWeight: FontWeight.w700)),
                              ]),
                            ),
                          )
                        : TextField(
                            controller: _text,
                            enabled: !_sending,
                            minLines: 1,
                            maxLines: 4,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _send(),
                            style: const TextStyle(color: Color(0xFF403652)),
                            decoration: InputDecoration(
                              hintText: _sending ? 'Uploading…' : 'Message...',
                              hintStyle: const TextStyle(color: Color(0xFF8B8198)),
                              filled: true,
                              fillColor: const Color(0xFFFFFCFF),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                            ),
                          ),
                  ),
                  IconButton(
                    onPressed: _sending ? null : _toggleVoiceNote,
                    tooltip: _recording ? 'Stop and send voice note' : 'Record voice note',
                    icon: Icon(_recording ? Icons.stop_circle : Icons.mic_none, color: Color(0xFF7254A4)),
                  ),
                  IconButton(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send, color: Color(0xFF7254A4)),
                  ),
                ],
              ),
            ),
          ),
        ],
      )),
    );
  }
}


class _ChatAudio extends StatefulWidget {
  final String url;
  const _ChatAudio({required this.url});
  @override
  State<_ChatAudio> createState() => _ChatAudioState();
}
class _ChatAudioState extends State<_ChatAudio> {
  late final AudioPlayer _player = AudioPlayer();
  bool _playing = false;
  @override
  void initState() { super.initState(); _player.playerStateStream.listen((s) { if (mounted) setState(() => _playing = s.playing); }); }
  @override
  void dispose() { _player.dispose(); super.dispose(); }
  Future<void> _toggle() async {
    try {
      if (_playing) { await _player.pause(); }
      else { await _player.setUrl(widget.url); await _player.play(); }
    } catch (_) {}
  }
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    IconButton(onPressed: _toggle, icon: Icon(_playing ? Icons.pause_circle : Icons.play_circle, color: const Color(0xFF7254A4))),
    const Text('Voice note', style: TextStyle(color: Color(0xFF403652))),
  ]);
}

class _ChatVideo extends StatefulWidget {
  final String url;
  const _ChatVideo({required this.url});
  @override
  State<_ChatVideo> createState() => _ChatVideoState();
}
class _ChatVideoState extends State<_ChatVideo> {
  late final VideoPlayerController _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  @override
  void initState() { super.initState(); _controller.initialize().then((_) { if (mounted) setState(() {}); }); }
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    if (!_controller.value.isInitialized) return const SizedBox(height: 110, child: Center(child: CircularProgressIndicator()));
    return AspectRatio(aspectRatio: _controller.value.aspectRatio, child: Stack(alignment: Alignment.center, children: [
      VideoPlayer(_controller),
      IconButton(onPressed: () { setState(() { _controller.value.isPlaying ? _controller.pause() : _controller.play(); }); },
        icon: Icon(_controller.value.isPlaying ? Icons.pause_circle : Icons.play_circle, size: 44, color: Colors.white)),
    ]));
  }
}


class _OutgoingCallScreen extends StatelessWidget {
  final String peerName;
  final String? peerAvatar;
  final String peerZoonlId;
  final String callType;
  final ValueListenable<String> status;
  final VoidCallback onCancel;

  const _OutgoingCallScreen({
    required this.peerName,
    required this.peerAvatar,
    required this.peerZoonlId,
    required this.callType,
    required this.status,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFE5FBF7),
              Color(0xFFEDE4FF),
              Color(0xFFFFE4EE),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 142,
                    height: 142,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF25C7C9), Color(0xFF9B65E8), Color(0xFFFF79A9)],
                      ),
                      boxShadow: const [
                        BoxShadow(color: Color(0x449B65E8), blurRadius: 24, spreadRadius: 3),
                      ],
                    ),
                    child: CircleAvatar(
                      backgroundColor: Colors.white,
                      backgroundImage: peerAvatar != null && peerAvatar!.startsWith('http')
                          ? NetworkImage(peerAvatar!)
                          : null,
                      child: peerAvatar == null || !peerAvatar!.startsWith('http')
                          ? const Icon(Icons.person, size: 64, color: Color(0xFF8061A8))
                          : null,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    peerName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFF38264F),
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'ZOONL ID: $peerZoonlId',
                    style: const TextStyle(color: Color(0xFF76658B), fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 26),
                  Icon(
                    callType == 'video' ? Icons.videocam_rounded : Icons.call_rounded,
                    size: 34,
                    color: const Color(0xFF7254A4),
                  ),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<String>(
                    valueListenable: status,
                    builder: (context, value, _) => Text(
                      value,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF60467F),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 34),
                  SizedBox(
                    width: 76,
                    height: 76,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE64F67),
                        shape: const CircleBorder(),
                      ),
                      onPressed: () {
                        onCancel();
                        Navigator.of(context).pop();
                      },
                      child: const Icon(Icons.call_end_rounded, size: 34),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text('Cancel call', style: TextStyle(color: Color(0xFF60467F))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PrivateCallScreen extends StatefulWidget {
  final String callId;
  final String peerName;
  final String callType;
  final String? peerAvatar;
  const PrivateCallScreen({required this.callId, required this.peerName, required this.callType, this.peerAvatar});
  @override
  State<PrivateCallScreen> createState() => _PrivateCallScreenState();
}

class _PrivateCallScreenState extends State<PrivateCallScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  Room? _room;
  RealtimeChannel? _callChannel;
  bool _connecting = true;
  bool _ending = false;
  String? _error;
  bool _muted = false;
  bool _cameraOn = true;

  @override
  void initState() {
    super.initState();
    _callChannel = _db.channel('private-call-screen-${widget.callId}')
      ..onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'private_call_requests',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'id',
          value: widget.callId,
        ),
        callback: (payload) {
          final status = payload.newRecord['call_status']?.toString() ?? '';
          if ((status == 'ended' || status == 'missed' || status == 'cancelled') &&
              !_ending && !_connecting && _error == null && mounted) {
            _ending = true;
            unawaited(_room?.disconnect());
            unawaited(Navigator.of(context).maybePop<void>().then<void>((_) {}));
          }
        },
      )
      ..subscribe();
    _connect();
  }

  Future<void> _connect() async {
    try {
      final microphonePermission = await Permission.microphone.request();
      if (!microphonePermission.isGranted) {
        throw Exception('Microphone permission is required for calls.');
      }
      if (widget.callType == 'video') {
        final cameraPermission = await Permission.camera.request();
        if (!cameraPermission.isGranted) {
          throw Exception('Camera permission is required for video calls.');
        }
      }

      final response = await _db.functions.invoke(
        'private-call-token',
        body: {'call_id': widget.callId},
      );
      if (response.status < 200 || response.status >= 300) {
        throw Exception('Call authorization failed.');
      }
      final data = Map<String, dynamic>.from(response.data as Map);
      final room = Room();
      _room = room;
      room.addListener(_changed);
      await room.connect(
        data['url'] as String,
        data['token'] as String,
        roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
      );
      await room.localParticipant?.setMicrophoneEnabled(true);
      if (widget.callType == 'video') {
        await room.localParticipant?.setCameraEnabled(true);
      }
      if (mounted) setState(() { _connecting = false; _error = null; });
    } catch (_) {
      try {
        await _db.rpc('zoonl_finish_private_call', params: {
          'p_call_id': widget.callId,
          'p_final_status': 'ended',
        });
      } catch (_) {}
      await _room?.disconnect();
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = 'Could not connect. Check internet and microphone/camera permissions.';
        });
      }
    }
  }

  void _changed() { if (mounted) setState(() {}); }

  VideoTrack? _remoteVideo() {
    final participants = _room?.remoteParticipants.values;
    if (participants == null) return null;
    for (final participant in participants) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (track is VideoTrack && publication.subscribed) return track;
      }
    }
    return null;
  }

  VideoTrack? _localVideo() {
    for (final publication in _room?.localParticipant?.videoTrackPublications ?? const []) {
      final track = publication.track;
      if (track is VideoTrack) return track;
    }
    return null;
  }

  Future<void> _toggleMute() async {
    _muted = !_muted;
    await _room?.localParticipant?.setMicrophoneEnabled(!_muted);
    if (mounted) setState(() {});
  }

  Future<void> _toggleCamera() async {
    _cameraOn = !_cameraOn;
    await _room?.localParticipant?.setCameraEnabled(_cameraOn);
    if (mounted) setState(() {});
  }

  Future<void> _end() async {
    if (_ending) return;
    _ending = true;
    try {
      await _db.rpc('zoonl_finish_private_call', params: {
        'p_call_id': widget.callId,
        'p_final_status': 'ended',
      });
    } catch (_) {}
    await _room?.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _room?.removeListener(_changed);
    _room?.disconnect();
    if (_callChannel != null) _db.removeChannel(_callChannel!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remote = _remoteVideo();
    final local = _localVideo();
    return PopScope(
      canPop: false,
      child: Scaffold(
      backgroundColor: const Color(0xFF101820),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(widget.callType == 'video' ? 'Video call' : 'Audio call'),
      ),
      body: Stack(children: [
        Positioned.fill(child: Container(
          color: const Color(0xFF182A38),
          child: widget.callType == 'video' && remote != null
            ? VideoTrackRenderer(remote)
            : Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircleAvatar(
                  radius: 48,
                  backgroundImage: widget.peerAvatar != null && widget.peerAvatar!.startsWith('http') ? NetworkImage(widget.peerAvatar!) : null,
                  child: widget.peerAvatar == null || !widget.peerAvatar!.startsWith('http') ? const Icon(Icons.person, size: 52) : null,
                ),
                const SizedBox(height: 12),
                Text(widget.peerName, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                Text(_connecting ? 'Connecting…' : _error ?? 'Connected', style: const TextStyle(color: Colors.white70)),
              ])),
        )),
        if (widget.callType == 'video' && local != null)
          Positioned(right: 14, top: 14, width: 104, height: 150,
            child: ClipRRect(borderRadius: BorderRadius.circular(12), child: VideoTrackRenderer(local))),
        if (_error != null)
          Positioned(left: 18,right: 18,bottom: 110,child: Text(_error!,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white))),
        Positioned(left:0,right:0,bottom:24,child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          IconButton.filled(onPressed:_toggleMute,icon:Icon(_muted?Icons.mic_off:Icons.mic)),
          if(widget.callType=='video') ...[
            const SizedBox(width:18),
            IconButton.filled(onPressed:_toggleCamera,icon:Icon(_cameraOn?Icons.videocam:Icons.videocam_off)),
          ],
          const SizedBox(width:18),
          IconButton.filled(onPressed:_end,style:IconButton.styleFrom(backgroundColor:Colors.red),icon:const Icon(Icons.call_end)),
        ])),
      ]),
      ),
    );
  }
}
