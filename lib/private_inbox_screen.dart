import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';
import 'package:livekit_client/livekit_client.dart' show Room, RoomOptions, VideoTrack, VideoTrackRenderer;
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'agency_host_portals_screen.dart';
import 'features/live_screen.dart';
import 'core/zoonl_theme.dart';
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
      final presence = ids.isEmpty ? <dynamic>[] : await _db.from('user_presence')
          .select('user_id,is_online,last_seen_at')
          .inFilter('user_id', ids.toList());

      final profileMap = <String, Map<String, dynamic>>{};
      for (final p in profiles) {
        profileMap[p['id'].toString()] = Map<String, dynamic>.from(p);
      }
      final publicMap = <String, Map<String, dynamic>>{};
      for (final p in publicProfiles) {
        publicMap[p['user_id'].toString()] = Map<String, dynamic>.from(p);
      }
      final presenceMap = <String, Map<String, dynamic>>{};
      for (final p in presence) {
        presenceMap[p['user_id'].toString()] = Map<String, dynamic>.from(p);
      }

      final grouped = <String, Map<String, dynamic>>{};
      for (final raw in messages as List) {
        final m = Map<String, dynamic>.from(raw);
        final other = (m['sender_id'] == uid ? m['receiver_id'] : m['sender_id']).toString();
        if (grouped.containsKey(other)) continue;
        final p = profileMap[other] ?? {};
        final pp = publicMap[other] ?? {};
        final online = presenceMap[other] ?? {};
        final unread = (messages as List).where((x) =>
          x['sender_id'] == other && x['receiver_id'] == uid && x['is_read'] != true).length;
        grouped[other] = {
          ...m,
          'other_id': other,
          'display_name': pp['display_name'] ?? p['display_name'] ?? pp['username'] ?? p['username'] ?? 'ZOONL User',
          'avatar_url': pp['avatar_url'] ?? p['avatar_url'],
          'zoonl_id': pp['zoonl_id'] ?? 'ID pending',
          'is_online': online['is_online'] == true,
          'last_seen_at': online['last_seen_at'] ?? pp['last_seen_at'],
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
    final body = (m['message'] ?? '').toString();
    if (body.startsWith('ZOONL_LIVE_SHARE:')) return 'Live shared • Tap to watch';
    return body;
  }

  @override
  Widget build(BuildContext context) {
    final unread = _notifications.where((n) => n['is_read'] != true).length;
    return Scaffold(
      backgroundColor: ZoonlTheme.background,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF7F0FF), Color(0xFFE8F8FF), Color(0xFFFFF0F5)],
          ),
        ),
        child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          children: [
            Row(children: [
              const Expanded(child: Text('INBOX', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: const Color(0xFF50366F)))),
              IconButton(onPressed: _load, icon: const Icon(Icons.refresh, color: Color(0xFF684B91))),
              IconButton(onPressed: () => setState(() => _showNotifications = !_showNotifications),
                icon: Stack(clipBehavior: Clip.none, children: [
                  const Icon(Icons.notifications_active_outlined, color: Color(0xFF684B91)),
                  if (unread > 0) Positioned(right: -7, top: -6, child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                    child: Text('$unread', style: const TextStyle(color: Colors.white, fontSize: 9)),
                  )),
                ])),
            ]),
            TextField(
              controller: _search,
              style: const TextStyle(color: Color(0xFF50366F)),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _startByZoonlId(),
              decoration: InputDecoration(
                hintText: 'Start a chat with ZOONL ID',
                hintStyle: const TextStyle(color: Color(0xFF9A83B6)),
                prefixIcon: const Icon(Icons.search, color: Color(0xFF8063A6)),
                suffixIcon: IconButton(onPressed: _startByZoonlId, icon: const Icon(Icons.arrow_forward, color: Color(0xFF684B91))),
                filled: true, fillColor: const Color(0xEFFFFFFF),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            if (_showNotifications) ...[
              const Text('NOTIFICATIONS', style: TextStyle(color: Color(0xFF684B91), fontWeight: FontWeight.w900)),
              for (final n in _notifications)
                Card(
                  color: const Color(0xFFF1E9FC),
                  child: ListTile(
                    leading: Icon((n['is_read'] == true) ? Icons.notifications_none : Icons.notifications_active, color: const Color(0xFF8B65B5)),
                    title: Text((n['title'] ?? 'Notification').toString(), style: const TextStyle(color: Color(0xFF50366F), fontWeight: FontWeight.w800)),
                    subtitle: Text((n['body'] ?? '').toString(), style: const TextStyle(color: Color(0xFF76618D))),
                    onTap: () => _openNotification(n),
                  ),
                ),
              const Divider(color: Color(0xFFD9C7ED)),
            ],
            const Text('CHATS', style: TextStyle(color: Color(0xFF684B91), fontWeight: FontWeight.w900)),
            if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (_error != null) ListTile(title: Text(_error!, style: const TextStyle(color: Color(0xFF684B91))), trailing: TextButton(onPressed: _load, child: const Text('Retry'))),
            if (!_loading && _rows.isEmpty && _error == null)
              const Padding(padding: EdgeInsets.all(30), child: Text('No conversations yet. Search a ZOONL ID above or open a user profile to start a message.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF76618D)))),
            for (final row in _rows)
              Card(
                color: const Color(0xEFFFFFFF),
                child: ListTile(
                  leading: Stack(children: [
                    CircleAvatar(radius: 25, backgroundImage: (row['avatar_url'] is String && (row['avatar_url'] as String).startsWith('http')) ? NetworkImage(row['avatar_url']) : null,
                      child: row['avatar_url'] == null ? const Icon(Icons.person, color: Colors.white) : null),
                    if (row['is_online'] == true) Positioned(right: 0,bottom: 0,child: Container(width: 12,height: 12,decoration: BoxDecoration(color: Colors.greenAccent,shape: BoxShape.circle,border: Border.all(color: Colors.white,width: 1.5)))),
                  ]),
                  title: Text((row['display_name'] ?? 'ZOONL User').toString(), style: const TextStyle(color: Color(0xFF50366F),fontWeight: FontWeight.w800)),
                  subtitle: Text('ID: ${row['zoonl_id']}  •  ${row['is_online'] == true ? 'Online' : 'Offline'}\n${_preview(row)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF76618D))),
                  isThreeLine: true,
                  trailing: (row['unread_count'] as int? ?? 0) > 0 ? CircleAvatar(radius: 12,backgroundColor: Colors.red,child: Text('${row['unread_count']}',style: const TextStyle(color: Colors.white,fontSize: 11))) : const Icon(Icons.chevron_right,color: Color(0xFF8063A6)),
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

class _PrivateChatScreenState extends State<PrivateChatScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  final TextEditingController _text = TextEditingController();
  final ScrollController _scroll = ScrollController();
  List<Map<String, dynamic>> _messages = [];
  bool _sending = false;
  bool _online = false;
  bool _isFriend = false;
  String? _myAvatar;
  bool _recording = false;
  DateTime? _recordStarted;
  double _recordingLevel = 0;
  StreamSubscription<Amplitude>? _amplitudeSubscription;
  final AudioRecorder _recorder = AudioRecorder();
  final ImagePicker _picker = ImagePicker();
  final Map<String, String> _mediaUrls = {};
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _load();
    _loadPresence();
    _loadFriendStatus();
    _loadMyAvatar();
    final myId = _db.auth.currentUser?.id;
    _channel = _db.channel('chat-$myId-${widget.peerId}')
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'private_messages',
        callback: (_) => _load(silent: true))
      ..onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'user_presence',
        callback: (_) => _loadPresence())
      ..subscribe();
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    _amplitudeSubscription?.cancel();
    _recorder.dispose();
    if (_channel != null) _db.removeChannel(_channel!);
    super.dispose();
  }

  Future<void> _loadMyAvatar() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final publicProfile = await _db.from('user_public_profiles')
          .select('avatar_url')
          .eq('user_id', uid)
          .maybeSingle();
      final profile = await _db.from('profiles')
          .select('avatar_url')
          .eq('id', uid)
          .maybeSingle();
      final avatar = (publicProfile?['avatar_url'] ?? profile?['avatar_url'])?.toString();
      if (mounted) setState(() => _myAvatar = avatar);
    } catch (_) {}
  }

  Future<void> _loadPresence() async {
    try {
      final p = await _db.from('user_presence').select('is_online').eq('user_id', widget.peerId).maybeSingle();
      if (mounted) setState(() => _online = p?['is_online'] == true);
    } catch (_) {}
  }

  Future<void> _loadFriendStatus() async {
    final myId = _db.auth.currentUser?.id;
    if (myId == null) return;
    try {
      final friendship = await _db.from('friendships')
          .select('id')
          .or('and(user_one.eq.$myId,user_two.eq.${widget.peerId}),and(user_one.eq.${widget.peerId},user_two.eq.$myId)')
          .maybeSingle();
      if (mounted) setState(() => _isFriend = friendship != null);
    } catch (_) {
      if (mounted) setState(() => _isFriend = false);
    }
  }

  Future<void> _load({bool silent = false}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final rows = await _db.from('private_messages').select('id,sender_id,receiver_id,message,message_type,media_path,media_mime_type,media_duration_ms,created_at,is_read,delivered_at,read_at')
        .or('and(sender_id.eq.$uid,receiver_id.eq.${widget.peerId}),and(sender_id.eq.${widget.peerId},receiver_id.eq.$uid)')
        .order('created_at');
      if (!mounted) return;
      final loaded = (rows as List).map((e) => Map<String,dynamic>.from(e)).toList();
      for (final m in loaded) {
        final path = m['media_path']?.toString();
        final id = m['id']?.toString();
        if (path != null && path.isNotEmpty && id != null && !_mediaUrls.containsKey(id)) {
          try {
            _mediaUrls[id] = await _db.storage.from('private-chat-media').createSignedUrl(path, 86400);
          } catch (_) {}
        }
      }
      if (!mounted) return;
      setState(() => _messages = loaded);
      _scrollToLatest(animated: silent);
      final unread = _messages.where((m) => m['receiver_id'] == uid && m['is_read'] != true).map((m) => m['id']).toList();
      if (unread.isNotEmpty) {
        await _db.from('private_messages').update({'is_read': true,'read_at':DateTime.now().toUtc().toIso8601String()}).inFilter('id',unread).eq('receiver_id',uid);
      }
    } catch (_) {}
  }

  void _scrollToLatest({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (animated) _scroll.animateTo(end, duration: const Duration(milliseconds: 240), curve: Curves.easeOut);
      else _scroll.jumpTo(end);
    });
  }

  String _formatMessageTime(dynamic value) {
    final date = DateTime.tryParse((value ?? '').toString())?.toLocal();
    if (date == null) return '';
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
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
      _scrollToLatest();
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
    if (uid == null) return;
    try {
      final call = await _db.from('private_call_requests').insert({
        'caller_id': uid,
        'callee_id': widget.peerId,
        'call_status': 'ringing',
        'call_type': type,
        'livekit_room': 'zoonl-private-${DateTime.now().microsecondsSinceEpoch}',
      }).select('id').single();
      final callId = call['id'].toString();
      final completer = Completer<String>();
      final channel = _db.channel('private-call-wait-$callId')
        ..onPostgresChanges(event: PostgresChangeEvent.update, schema: 'public', table: 'private_call_requests',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: callId),
          callback: (payload) {
            final status = payload.newRecord['call_status']?.toString() ?? '';
            if (!completer.isCompleted && status != 'ringing') completer.complete(status);
          })
        ..subscribe();
      try {
        final initial = await _db.from('private_call_requests').select('call_status').eq('id', callId).single();
        final initialStatus = initial['call_status']?.toString() ?? '';
        if (initialStatus != 'ringing' && !completer.isCompleted) completer.complete(initialStatus);
      } catch (_) {}
      if (!completer.isCompleted) { try { await FlutterRingtonePlayer().playRingtone(volume: 0.85); } catch (_) {} }
      String status;
      try {
        status = await completer.future.timeout(const Duration(seconds: 45), onTimeout: () => 'missed');
      } finally {
        try { await FlutterRingtonePlayer().stop(); } catch (_) {}
        await _db.removeChannel(channel);
      }
      if (status == 'accepted' && mounted) {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _PrivateCallScreen(
          callId: callId, peerName: widget.peerName, callType: type)));
      } else {
        if (status == 'missed') {
          await _db.from('private_call_requests').update({
            'call_status': 'missed',
            'ended_at': DateTime.now().toUtc().toIso8601String(),
          }).eq('id', callId);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(status == 'rejected' ? 'Call declined.' : status == 'missed' ? 'No answer.' : status == 'unreachable' ? 'Call service or network could not connect.' : 'Call ended.')),
          );
        }
      }
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message.contains('friends') ? 'Audio and video calls are available to friends only.' : 'Call could not start.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Call could not start.')));
    }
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
      final mime = type == 'video' ? 'video/mp4' : type == 'audio' ? 'audio/m4a' : safeExt == 'png' ? 'image/png' : safeExt == 'webp' ? 'image/webp' : 'image/jpeg';
      path = '$uid/${widget.peerId}/${DateTime.now().microsecondsSinceEpoch}.$safeExt';
      await _db.storage.from('private-chat-media').uploadBinary(path, await file.readAsBytes(),
        fileOptions: FileOptions(contentType: mime, upsert: false));
      await _db.from('private_messages').insert({
        'sender_id': uid, 'receiver_id': widget.peerId,
        'message': type == 'audio' ? 'Voice note' : type == 'video' ? 'Video' : 'Photo',
        'message_type': type, 'media_path': path, 'media_mime_type': mime,
        if (durationMs != null) 'media_duration_ms': durationMs,
      });
      await _load(silent: true);
      _scrollToLatest();
    } catch (_) {
      if (path != null) {
        try { await _db.storage.from('private-chat-media').remove([path]); } catch (_) {}
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Upload failed. Check the file and recipient privacy settings.')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _cancelVoiceNote() async {
    try {
      final path = await _recorder.stop();
      await _amplitudeSubscription?.cancel();
      _amplitudeSubscription = null;
      if (path != null) { final file = File(path); if (await file.exists()) await file.delete(); }
    } catch (_) {}
    if (mounted) setState(() { _recording = false; _recordStarted = null; _recordingLevel = 0; });
  }

  Future<void> _toggleVoiceNote() async {
    if (_recording) {
      final path = await _recorder.stop();
      final started = _recordStarted;
      await _amplitudeSubscription?.cancel();
      _amplitudeSubscription = null;
      if (mounted) setState(() { _recording = false; _recordStarted = null; _recordingLevel = 0; });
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
      if (mounted) setState(() { _recording = true; _recordStarted = DateTime.now(); _recordingLevel = 0; });
      _amplitudeSubscription?.cancel();
      _amplitudeSubscription = _recorder.onAmplitudeChanged(const Duration(milliseconds: 120)).listen((a) {
        if (mounted && _recording) setState(() => _recordingLevel = (1 + a.current / 60).clamp(0.0, 1.0));
      });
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

  Future<void> _saveMedia(String url, String type, {String extension = 'mp4'}) async {
    final client = HttpClient();
    File? temp;
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) throw HttpException('Media download failed');
      final bytes = await consolidateHttpClientResponseBytes(response);
      if (bytes.isEmpty) throw const FormatException('Empty media');
      if (type == 'image') {
        await Gal.putImageBytes(bytes, name: 'zoonl_photo_${DateTime.now().millisecondsSinceEpoch}');
      } else {
        final ext = RegExp(r'^[a-zA-Z0-9]{2,5}
    final id = message['id']?.toString();
    final path = message['media_path']?.toString();
    if (id == null || path == null || path.isEmpty) return;
    try {
      final url = await _db.storage.from('private-chat-media').createSignedUrl(path, 86400);
      if (mounted) setState(() => _mediaUrls[id] = url);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This voice note or attachment could not be loaded.')),
        );
      }
    }
  }

  Future<void> _openSharedLive(Map<String, dynamic> data) async {
    final roomId = (data['room_id'] ?? '').toString();
    if (roomId.isEmpty) return;
    try {
      final room = await _db.from('live_rooms')
          .select('id,room_type,is_live,is_private,is_locked')
          .eq('id', roomId).maybeSingle();
      if (!mounted) return;
      if (room == null || room['is_live'] != true ||
          room['is_private'] == true || room['is_locked'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This Live is no longer available.')));
        return;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (data['host_name'] ?? 'ZOONL Host').toString(),
          userId: (data['zoonl_id'] ?? '').toString(),
          joinRoomId: roomId,
          roomType: (room['room_type'] ?? data['room_type'] ?? 'video').toString(),
        ),
      ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open this Live: $error')));
    }
  }

  Widget _liveShareCard(Map<String, dynamic> data) {
    final poster = (data['poster_url'] ?? '').toString();
    final avatar = (data['host_avatar'] ?? '').toString();
    final hostName = (data['host_name'] ?? 'ZOONL Host').toString();
    final roomName = (data['room_name'] ?? 'Live Broadcast').toString();
    return InkWell(
      onTap: () => _openSharedLive(data),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 252,
        decoration: BoxDecoration(
          color: const Color(0xFF38264F),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFFFD98C), width: 1.1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 128,
            width: double.infinity,
            child: Stack(fit: StackFit.expand, children: [
              if (poster.startsWith('http'))
                Image.network(poster, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const ColoredBox(
                    color: Color(0xFF51406A),
                    child: Icon(Icons.live_tv_rounded, color: Colors.white70, size: 42)))
              else
                const ColoredBox(color: Color(0xFF51406A),
                  child: Icon(Icons.live_tv_rounded, color: Colors.white70, size: 42)),
              Positioned(left: 8, top: 8, child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: Colors.redAccent,
                  borderRadius: BorderRadius.circular(20)),
                child: const Text('LIVE', style: TextStyle(color: Colors.white,
                  fontSize: 10, fontWeight: FontWeight.w900)))),
              const Center(child: Icon(Icons.play_circle_fill_rounded,
                color: Colors.white, size: 42)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              CircleAvatar(radius: 20,
                backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                child: avatar.startsWith('http') ? null :
                  const Icon(Icons.person, color: Colors.white)),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(hostName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white,
                      fontWeight: FontWeight.w900, fontSize: 13)),
                  Text(roomName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFFFE2A3), fontSize: 11)),
                  const Text('Tap to join the live room',
                    style: TextStyle(color: Colors.white70, fontSize: 9)),
                ])),
              const Icon(Icons.arrow_forward_ios_rounded,
                color: Color(0xFFFFE2A3), size: 14),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _mediaContent(Map<String, dynamic> message) {
    final type = (message['message_type'] ?? 'text').toString();
    final body = (message['message'] ?? '').toString();
    if (type == 'text' && body.startsWith('ZOONL_LIVE_SHARE:')) {
      try {
        final data = Map<String, dynamic>.from(
          jsonDecode(body.substring('ZOONL_LIVE_SHARE:'.length)) as Map);
        return _liveShareCard(data);
      } catch (_) {
        return const Text('Live invitation could not be displayed.',
          style: TextStyle(color: Colors.white));
      }
    }
    final url = _mediaUrls[message['id']?.toString()];
    if (url == null) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(type == 'audio' ? Icons.graphic_eq : type == 'video' ? Icons.videocam : Icons.image,
            color: Colors.white),
        const SizedBox(width: 7),
        Text(type == 'audio' ? 'Voice note not loaded' : type == 'video' ? 'Video not loaded' : 'Photo not loaded',
            style: const TextStyle(color: Colors.white, fontSize: 12)),
        TextButton(
          onPressed: () => _refreshMediaUrl(message),
          child: const Text('LOAD', style: TextStyle(color: Color(0xFFFFE39A), fontSize: 10)),
        ),
      ]);
    }
    if (type == 'image') {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        InkWell(onTap: () => _openMediaViewer(url, video: false),
          child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(url, width: 220, fit: BoxFit.cover))),
        TextButton.icon(onPressed: () => _saveMedia(url, 'image'),
          icon: const Icon(Icons.download_rounded, size: 16, color: Color(0xFFFFE39A)),
          label: const Text('SAVE PHOTO', style: TextStyle(color: Color(0xFFFFE39A), fontSize: 10))),
      ]);
    }
    if (type == 'video') {
      final storedPath = (message['media_path'] ?? '').toString();
      final ext = storedPath.contains('.') ? storedPath.split('.').last : 'mp4';
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        SizedBox(width: 230, child: _ChatVideo(url: url, onOpen: () => _openMediaViewer(url, video: true, extension: ext))),
        TextButton.icon(onPressed: () => _saveMedia(url, 'video', extension: ext),
          icon: const Icon(Icons.download_rounded, size: 16, color: Color(0xFFFFE39A)),
          label: const Text('DOWNLOAD VIDEO', style: TextStyle(color: Color(0xFFFFE39A), fontSize: 10))),
      ]);
    }
    if (type == 'audio') {
      return _ChatAudio(
        url: url,
        durationMs: (message['media_duration_ms'] as num?)?.toInt(),
      );
    }
    return Text((message['message'] ?? '').toString(), style: const TextStyle(color: Colors.white));
  }

  @override
  Widget build(BuildContext context) {
    final uid = _db.auth.currentUser?.id;
    return Scaffold(
      backgroundColor: ZoonlTheme.background,
      appBar: AppBar(
        backgroundColor: const Color(0xFFEFE5FF),
        foregroundColor: const Color(0xFF50366F),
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
                    style: const TextStyle(fontSize: 10, color: Color(0xFF8C78A5)),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_isFriend) ...[
            IconButton(
              tooltip: 'Audio call',
              onPressed: () => _startCall('audio'),
              icon: const Icon(Icons.call),
            ),
            IconButton(
              tooltip: 'Video call',
              onPressed: () => _startCall('video'),
              icon: const Icon(Icons.videocam),
            ),
          ],
        ],
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF7F0FF), Color(0xFFE8F8FF), Color(0xFFFFF0F5)],
          ),
        ),
        child: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                final mine = message['sender_id'] == uid;
                final avatarUrl = mine ? _myAvatar : widget.peerAvatar;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (!mine) ...[
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: const Color(0xFFDCCCF7),
                          backgroundImage: avatarUrl != null && avatarUrl.startsWith('http') ? NetworkImage(avatarUrl) : null,
                          child: avatarUrl == null || !avatarUrl.startsWith('http')
                              ? const Icon(Icons.person, size: 17, color: Color(0xFF6C5793)) : null,
                        ),
                        const SizedBox(width: 7),
                      ],
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .72),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: mine
                                  ? const [Color(0xFF497F8A), Color(0xFF5575A5)]
                                  : const [Color(0xFF7055A5), Color(0xFF8066B5)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(17),
                              topRight: const Radius.circular(17),
                              bottomLeft: Radius.circular(mine ? 17 : 5),
                              bottomRight: Radius.circular(mine ? 5 : 17),
                            ),
                            border: Border.all(color: const Color(0xFFD9C7F4), width: .8),
                            boxShadow: const [
                              BoxShadow(color: Color(0x22765AA8), blurRadius: 8, offset: Offset(0, 3)),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                                Flexible(child: Text(mine ? 'You' : widget.peerName, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800))),
                                const SizedBox(width: 10),
                                Text(_formatMessageTime(message['created_at']), style: const TextStyle(color: Colors.white70, fontSize: 9)),
                              ]),
                              const SizedBox(height: 5),
                              _mediaContent(message),
                              if (mine)
                                Text(
                                  message['read_at'] != null
                                      ? 'Read'
                                      : message['delivered_at'] != null
                                          ? 'Delivered'
                                          : 'Sent',
                                  style: const TextStyle(color: Colors.white70, fontSize: 9),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (mine) ...[
                        const SizedBox(width: 7),
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: const Color(0xFFDCCCF7),
                          backgroundImage: avatarUrl != null && avatarUrl.startsWith('http') ? NetworkImage(avatarUrl) : null,
                          child: avatarUrl == null || !avatarUrl.startsWith('http')
                              ? const Icon(Icons.person, size: 17, color: Color(0xFF6C5793)) : null,
                        ),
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
              child: _recording ? Row(children: [
                const Icon(Icons.fiber_manual_record, color: Colors.red, size: 14),
                const SizedBox(width: 8),
                Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Recording voice note  ${_recordStarted == null ? "00:00" : _formatElapsed(DateTime.now().difference(_recordStarted!))}', style: const TextStyle(color: Color(0xFF684B91), fontSize: 11, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 5),
                  SizedBox(height: 22, child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: List.generate(24, (i) {
                    final wave = (0.2 + _recordingLevel * (((i * 7) % 11 + 1) / 11)).clamp(0.15, 1.0);
                    return Container(width: 3, height: 5 + wave * 17, decoration: BoxDecoration(color: const Color(0xFF8066B5), borderRadius: BorderRadius.circular(4)));
                  }))),
                ])),
                IconButton.filled(onPressed: _sending ? null : _toggleVoiceNote, style: IconButton.styleFrom(backgroundColor: const Color(0xFF684B91)), icon: const Icon(Icons.send_rounded, color: Colors.white)),
                IconButton(onPressed: _cancelVoiceNote, tooltip: 'Cancel recording', icon: const Icon(Icons.close_rounded, color: Colors.red)),
              ]) : Row(
                children: [
                  IconButton(
                    onPressed: _sending ? null : _showAttachmentOptions,
                    tooltip: 'Attach photo or video',
                    icon: const Icon(Icons.attach_file, color: Color(0xFF684B91)),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _text,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Message...',
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _sending ? null : _toggleVoiceNote,
                    tooltip: _recording ? 'Stop and send voice note' : 'Record voice note',
                    icon: Icon(_recording ? Icons.stop_circle : Icons.mic_none, color: _recording ? Colors.red : const Color(0xFF684B91)),
                  ),
                  IconButton(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send, color: Color(0xFF684B91)),
                  ),
                ],
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }
}


class _ChatAudio extends StatefulWidget {
  final String url;
  final int? durationMs;
  const _ChatAudio({required this.url, this.durationMs});
  @override
  State<_ChatAudio> createState() => _ChatAudioState();
}

class _ChatAudioState extends State<_ChatAudio> {
  late final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _stateSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  bool _playing = false;
  bool _loading = true;
  String? _error;
  Duration _position = Duration.zero;
  Duration? _duration;

  @override
  void initState() {
    super.initState();
    _stateSubscription = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _playing = state.playing;
        if (state.processingState == ProcessingState.completed) {
          _position = Duration.zero;
        }
      });
    });
    _durationSubscription = _player.durationStream.listen((value) {
      if (mounted && value != null) setState(() => _duration = value);
    });
    _positionSubscription = _player.positionStream.listen((value) {
      if (mounted) setState(() => _position = value);
    });
    _prepare();
  }

  Future<void> _prepare() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      await _player.stop();
      final duration = await _player.setUrl(widget.url);
      if (!mounted) return;
      setState(() {
        _duration = duration ?? (widget.durationMs == null
            ? null
            : Duration(milliseconds: widget.durationMs!));
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _error = 'Voice note unavailable';
      });
    }
  }

  String _time(Duration value) {
    final seconds = value.inSeconds;
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    final padded = remainder < 10 ? '0$remainder' : '$remainder';
    return '$minutes:$padded';
  }

  Future<void> _toggle() async {
    if (_loading || _error != null) return;
    try {
      if (_playing) {
        await _player.pause();
      } else {
        if (_player.processingState == ProcessingState.completed) {
          await _player.seek(Duration.zero);
        }
        await _player.play();
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not play voice note');
    }
  }

  @override
  void dispose() {
    _stateSubscription?.cancel();
    _durationSubscription?.cancel();
    _positionSubscription?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _duration ??
        (widget.durationMs == null ? Duration.zero : Duration(milliseconds: widget.durationMs!));
    final totalMs = total.inMilliseconds;
    final progress = totalMs <= 0
        ? 0.0
        : (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final bars = <double>[8, 14, 10, 20, 13, 24, 16, 11, 21, 15, 25, 12, 18, 9, 22, 14, 19, 10, 23, 13];
    return SizedBox(
      width: 250,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _loading || _error != null ? null : _toggle,
            icon: _loading
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(_playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
                    size: 34, color: const Color(0xFFFFD98A)),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _error ?? 'Voice note',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    for (var i = 0; i < bars.length; i++)
                      Container(
                        width: 3,
                        height: bars[i],
                        decoration: BoxDecoration(
                          color: i / bars.length <= progress
                              ? const Color(0xFFFFD98A)
                              : Colors.white54,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_time(_position),
                        style: const TextStyle(color: Colors.white70, fontSize: 10)),
                    Text(_time(total),
                        style: const TextStyle(color: Colors.white70, fontSize: 10)),
                  ],
                ),
                if (totalMs > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                        overlayShape: SliderComponentShape.noOverlay,
                        activeTrackColor: const Color(0xFFFFD98A),
                        inactiveTrackColor: Colors.white24,
                        thumbColor: const Color(0xFFFFD98A),
                      ),
                      child: Slider(
                        min: 0,
                        max: totalMs.toDouble(),
                        value: _position.inMilliseconds.clamp(0, totalMs).toDouble(),
                        onChanged: _loading || _error != null
                            ? null
                            : (value) => _player.seek(Duration(milliseconds: value.round())),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatVideo extends StatefulWidget {
  final String url;
  final VoidCallback onOpen;
  const _ChatVideo({required this.url, required this.onOpen});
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
    return InkWell(onTap: widget.onOpen, borderRadius: BorderRadius.circular(10),
      child: AspectRatio(aspectRatio: _controller.value.aspectRatio,
        child: Stack(alignment: Alignment.center, children: [VideoPlayer(_controller), const Icon(Icons.play_circle_fill_rounded, size: 48, color: Colors.white)])));
  }
}

class _ChatMediaViewer extends StatefulWidget {
  final String url;
  final bool isVideo;
  final VoidCallback onSave;
  const _ChatMediaViewer({required this.url, required this.isVideo, required this.onSave});
  @override
  State<_ChatMediaViewer> createState() => _ChatMediaViewerState();
}
class _ChatMediaViewerState extends State<_ChatMediaViewer> {
  VideoPlayerController? _controller;
  @override
  void initState() {
    super.initState();
    if (widget.isVideo) {
      final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      _controller = c;
      c.initialize().then((_) async { if (!mounted) return; await c.play(); if (mounted) setState(() {}); })
        .catchError((_) { if (mounted) setState(() {}); });
    }
  }
  @override
  void dispose() { _controller?.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final c = _controller;
    return Scaffold(backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white,
        title: Text(widget.isVideo ? 'Video' : 'Photo'),
        actions: [IconButton(tooltip: 'Save to Gallery', onPressed: widget.onSave, icon: const Icon(Icons.download_rounded))]),
      body: Center(child: widget.isVideo
        ? (c == null || !c.value.isInitialized ? const CircularProgressIndicator(color: Colors.white)
          : GestureDetector(onTap: () async { if (c.value.isPlaying) { await c.pause(); } else { await c.play(); } if (mounted) setState(() {}); },
            child: AspectRatio(aspectRatio: c.value.aspectRatio, child: Stack(alignment: Alignment.center, children: [
              VideoPlayer(c), if (!c.value.isPlaying) const Icon(Icons.play_circle_fill_rounded, size: 68, color: Colors.white),
            ]))))
        : InteractiveViewer(minScale: 0.7, maxScale: 4, child: Image.network(widget.url, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, color: Colors.white70, size: 52)))),
    );
  }
}


class PrivateCallListener extends StatefulWidget {
  final Widget child;
  const PrivateCallListener({super.key, required this.child});

  @override
  State<PrivateCallListener> createState() => _PrivateCallListenerState();
}

class _PrivateCallListenerState extends State<PrivateCallListener> with WidgetsBindingObserver {
  final SupabaseClient _db = Supabase.instance.client;
  final Set<String> _handledCallIds = {};
  RealtimeChannel? _callChannel;
  StreamSubscription<AuthState>? _authSubscription;
  String? _activeUid;
  bool _showingCallDialog = false;
  String? _activeCallId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attach(_db.auth.currentUser?.id);
    _authSubscription = _db.auth.onAuthStateChange.listen((state) {
      unawaited(_attach(state.session?.user.id));
    });
  }

  Future<void> _attach(String? uid) async {
    if (_activeUid == uid) {
      if (uid != null) unawaited(_loadPendingCalls(uid));
      return;
    }
    _activeUid = uid;
    final previous = _callChannel;
    _callChannel = null;
    if (previous != null) {
      try { await _db.removeChannel(previous); } catch (_) {}
    }
    if (uid == null || !mounted) return;

    _callChannel = _db.channel('global-private-calls-$uid')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'private_call_requests',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'callee_id',
          value: uid,
        ),
        callback: (payload) {
          final row = Map<String, dynamic>.from(payload.newRecord);
          if (row['call_status'] == 'ringing') {
            unawaited(_handleIncomingCall(row, uid));
          }
        },
      )
      ..subscribe();
    unawaited(_loadPendingCalls(uid));
  }

  Future<void> _loadPendingCalls(String uid) async {
    try {
      final rows = await _db.from('private_call_requests')
          .select('id,caller_id,callee_id,call_status,call_type')
          .eq('callee_id', uid)
          .eq('call_status', 'ringing')
          .order('created_at', ascending: false)
          .limit(5);
      for (final raw in rows) {
        if (!mounted) return;
        await _handleIncomingCall(Map<String, dynamic>.from(raw), uid);
      }
    } catch (_) {}
  }

  Future<void> _handleIncomingCall(Map<String, dynamic> call, String uid) async {
    final callId = (call['id'] ?? '').toString();
    final callerId = (call['caller_id'] ?? '').toString();
    if (!mounted || callId.isEmpty || callerId.isEmpty ||
        call['call_status'] != 'ringing' || !_handledCallIds.add(callId)) return;
    if (_showingCallDialog || _activeCallId != null) {
      try {
        await _db.from('private_call_requests').update({
          'call_status': 'unreachable',
          'ended_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', callId).eq('callee_id', uid).eq('call_status', 'ringing');
      } catch (_) {}
      return;
    }

    _showingCallDialog = true;
    var callerName = 'ZOONL User';
    try {
      final publicProfile = await _db.from('user_public_profiles')
          .select('display_name,username')
          .eq('user_id', callerId)
          .maybeSingle();
      callerName = (publicProfile?['display_name'] ??
          publicProfile?['username'] ?? callerName).toString();
    } catch (_) {}

    if (!mounted) {
      _showingCallDialog = false;
      return;
    }
    final video = call['call_type'] == 'video';
    bool? answer;
    try {
      try { await FlutterRingtonePlayer().playRingtone(volume: 1.0); } catch (_) {}
      answer = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFF8F3FF),
        title: Text(video ? 'Incoming video call' : 'Incoming audio call',
          style: const TextStyle(color: Color(0xFF49366F), fontWeight: FontWeight.w900)),
        content: Text('$callerName is calling you.',
          style: const TextStyle(color: Color(0xFF51476A))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('DECLINE')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ANSWER')),
        ],
      ),
      );
    } finally {
      try { await FlutterRingtonePlayer().stop(); } catch (_) {}
    }
    _showingCallDialog = false;
    if (!mounted) return;

    try {
      final latest = await _db.from('private_call_requests')
          .select('call_status')
          .eq('id', callId)
          .eq('callee_id', uid)
          .maybeSingle();
      if (latest?['call_status'] != 'ringing') return;

      final updated = await _db.from('private_call_requests').update({
        'call_status': answer == true ? 'accepted' : 'rejected',
        if (answer == true) 'answered_at': DateTime.now().toUtc().toIso8601String(),
        if (answer != true) 'ended_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', callId).eq('callee_id', uid).eq('call_status', 'ringing')
        .select('id').maybeSingle();
      if (answer == true && updated != null && mounted) {
        _activeCallId = callId;
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => _PrivateCallScreen(
            callId: callId,
            peerName: callerName,
            callType: video ? 'video' : 'audio',
          ),
        ));
        _activeCallId = null;
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not answer this call.')),
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _activeUid != null) {
      unawaited(_loadPendingCalls(_activeUid!));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    final channel = _callChannel;
    if (channel != null) unawaited(_db.removeChannel(channel));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _PrivateCallScreen extends StatefulWidget {
  final String callId;
  final String peerName;
  final String callType;
  const _PrivateCallScreen({required this.callId, required this.peerName, required this.callType});
  @override
  State<_PrivateCallScreen> createState() => _PrivateCallScreenState();
}

class _PrivateCallScreenState extends State<_PrivateCallScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  Room? _room;
  RealtimeChannel? _callStateChannel;
  bool _connecting = true;
  bool _ending = false;
  String? _error;
  bool _muted = false;
  bool _cameraOn = true;
  bool _frontCamera = true;

  @override
  void initState() { super.initState(); _watchCallStatus(); _connect(); }

  void _watchCallStatus() {
    _callStateChannel = _db.channel('private-call-state-${widget.callId}')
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
          if (['ended', 'rejected', 'missed', 'unreachable'].contains(status)) {
            unawaited(_closeFromRemote());
          }
        },
      )
      ..subscribe();
  }

  Future<void> _closeFromRemote() async {
    if (_ending || !mounted || _error != null) return;
    _ending = true;
    await _room?.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _connect() async {
    try {
      final response = await _db.functions.invoke('private-call-token', body: {'call_id': widget.callId});
      if (response.status < 200 || response.status >= 300) throw Exception('Call authorization failed');
      final data = Map<String,dynamic>.from(response.data as Map);
      final room = Room();
      _room = room;
      room.addListener(_changed);
      await room.connect(data['url'] as String, data['token'] as String,
        roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true));
      await room.localParticipant?.setMicrophoneEnabled(true);
      if (widget.callType == 'video') {
        final permission = await Permission.camera.request();
        if (!permission.isGranted) throw Exception('Camera permission is required for video calls');
        await room.localParticipant?.setCameraEnabled(true);
      }
      if (mounted) setState(() { _connecting = false; _error = null; });
    } catch (error) {
      final detail = error.toString().toLowerCase();
      final message = detail.contains('server configuration incomplete')
          ? 'The private-call service needs its LiveKit configuration checked.'
          : detail.contains('friends only')
              ? 'Private calls are available to friends only.'
              : detail.contains('unauthorized')
                  ? 'Please sign in again before starting a call.'
                  : 'Call connection failed. Check your network and microphone or camera permission.';
      if (mounted) setState(() { _connecting = false; _error = message; });
      try {
        await _db.from('private_call_requests').update({
          'call_status': 'unreachable',
          'ended_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', widget.callId).eq('call_status', 'accepted');
      } catch (_) {}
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

  Future<void> _switchCamera() async {
    final track = _localVideo();
    if (track is! LocalVideoTrack) return;
    try {
      await track.setCameraPosition(_frontCamera ? CameraPosition.back : CameraPosition.front);
      if (mounted) setState(() => _frontCamera = !_frontCamera);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not switch camera on this device.')));
    }
  }

  Future<void> _end() async {
    if (_ending) return;
    _ending = true;
    try {
      await _db.from('private_call_requests').update({
        'call_status': 'ended',
        'ended_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', widget.callId);
    } catch (_) {}
    await _room?.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _room?.removeListener(_changed);
    _room?.disconnect();
    final channel = _callStateChannel;
    if (channel != null) unawaited(_db.removeChannel(channel));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remote = _remoteVideo();
    final local = _localVideo();
    return Scaffold(
      backgroundColor: const Color(0xFFEFE5FA),
      appBar: AppBar(title: Text(widget.callType == 'video' ? 'Video call' : 'Audio call')),
      body: Stack(children: [
        Positioned.fill(child: Container(
          color: const Color(0xFF8B72AA),
          child: widget.callType == 'video' && remote != null
            ? VideoTrackRenderer(remote)
            : Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircleAvatar(radius: 48, child: Icon(Icons.person, size: 52)),
                const SizedBox(height: 12),
                Text(widget.peerName, style: const TextStyle(color: Color(0xFF50366F), fontSize: 20, fontWeight: FontWeight.w800)),
                Text(_connecting ? 'Connecting…' : _error ?? 'Connected', style: const TextStyle(color: Color(0xFF5E4A78))),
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
            const SizedBox(width:18),
            IconButton.filled(onPressed:_switchCamera,icon:const Icon(Icons.cameraswitch_rounded)),
          ],
          const SizedBox(width:18),
          IconButton.filled(onPressed:_end,style:IconButton.styleFrom(backgroundColor:Colors.red),icon:const Icon(Icons.call_end)),
        ])),
      ]),
    );
  }
}
).hasMatch(extension) ? extension.toLowerCase() : 'mp4';
        final dir = await getTemporaryDirectory();
        temp = File('${dir.path}/zoonl_video_${DateTime.now().microsecondsSinceEpoch}.$ext');
        await temp.writeAsBytes(bytes, flush: true);
        await Gal.putVideo(temp.path);
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(type == 'image' ? 'Photo saved to Gallery.' : 'Video saved to Gallery.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save this media. Please try again.')));
    } finally {
      client.close(force: true);
      if (temp != null) { try { if (await temp.exists()) await temp.delete(); } catch (_) {} }
    }
  }

  void _openMediaViewer(String url, {required bool video, String extension = 'mp4'}) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _ChatMediaViewer(
      url: url, isVideo: video,
      onSave: () => _saveMedia(url, video ? 'video' : 'image', extension: extension),
    )));
  }

  Future<void> _refreshMediaUrl(Map<String, dynamic> message) async {
    final id = message['id']?.toString();
    final path = message['media_path']?.toString();
    if (id == null || path == null || path.isEmpty) return;
    try {
      final url = await _db.storage.from('private-chat-media').createSignedUrl(path, 86400);
      if (mounted) setState(() => _mediaUrls[id] = url);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This voice note or attachment could not be loaded.')),
        );
      }
    }
  }

  Future<void> _openSharedLive(Map<String, dynamic> data) async {
    final roomId = (data['room_id'] ?? '').toString();
    if (roomId.isEmpty) return;
    try {
      final room = await _db.from('live_rooms')
          .select('id,room_type,is_live,is_private,is_locked')
          .eq('id', roomId).maybeSingle();
      if (!mounted) return;
      if (room == null || room['is_live'] != true ||
          room['is_private'] == true || room['is_locked'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This Live is no longer available.')));
        return;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => LiveScreen(
          userName: (data['host_name'] ?? 'ZOONL Host').toString(),
          userId: (data['zoonl_id'] ?? '').toString(),
          joinRoomId: roomId,
          roomType: (room['room_type'] ?? data['room_type'] ?? 'video').toString(),
        ),
      ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open this Live: $error')));
    }
  }

  Widget _liveShareCard(Map<String, dynamic> data) {
    final poster = (data['poster_url'] ?? '').toString();
    final avatar = (data['host_avatar'] ?? '').toString();
    final hostName = (data['host_name'] ?? 'ZOONL Host').toString();
    final roomName = (data['room_name'] ?? 'Live Broadcast').toString();
    return InkWell(
      onTap: () => _openSharedLive(data),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 252,
        decoration: BoxDecoration(
          color: const Color(0xFF38264F),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFFFD98C), width: 1.1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 128,
            width: double.infinity,
            child: Stack(fit: StackFit.expand, children: [
              if (poster.startsWith('http'))
                Image.network(poster, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const ColoredBox(
                    color: Color(0xFF51406A),
                    child: Icon(Icons.live_tv_rounded, color: Colors.white70, size: 42)))
              else
                const ColoredBox(color: Color(0xFF51406A),
                  child: Icon(Icons.live_tv_rounded, color: Colors.white70, size: 42)),
              Positioned(left: 8, top: 8, child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: Colors.redAccent,
                  borderRadius: BorderRadius.circular(20)),
                child: const Text('LIVE', style: TextStyle(color: Colors.white,
                  fontSize: 10, fontWeight: FontWeight.w900)))),
              const Center(child: Icon(Icons.play_circle_fill_rounded,
                color: Colors.white, size: 42)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              CircleAvatar(radius: 20,
                backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                child: avatar.startsWith('http') ? null :
                  const Icon(Icons.person, color: Colors.white)),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(hostName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white,
                      fontWeight: FontWeight.w900, fontSize: 13)),
                  Text(roomName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFFFE2A3), fontSize: 11)),
                  const Text('Tap to join the live room',
                    style: TextStyle(color: Colors.white70, fontSize: 9)),
                ])),
              const Icon(Icons.arrow_forward_ios_rounded,
                color: Color(0xFFFFE2A3), size: 14),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _mediaContent(Map<String, dynamic> message) {
    final type = (message['message_type'] ?? 'text').toString();
    final body = (message['message'] ?? '').toString();
    if (type == 'text' && body.startsWith('ZOONL_LIVE_SHARE:')) {
      try {
        final data = Map<String, dynamic>.from(
          jsonDecode(body.substring('ZOONL_LIVE_SHARE:'.length)) as Map);
        return _liveShareCard(data);
      } catch (_) {
        return const Text('Live invitation could not be displayed.',
          style: TextStyle(color: Colors.white));
      }
    }
    final url = _mediaUrls[message['id']?.toString()];
    if (url == null) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(type == 'audio' ? Icons.graphic_eq : type == 'video' ? Icons.videocam : Icons.image,
            color: Colors.white),
        const SizedBox(width: 7),
        Text(type == 'audio' ? 'Voice note not loaded' : type == 'video' ? 'Video not loaded' : 'Photo not loaded',
            style: const TextStyle(color: Colors.white, fontSize: 12)),
        TextButton(
          onPressed: () => _refreshMediaUrl(message),
          child: const Text('LOAD', style: TextStyle(color: Color(0xFFFFE39A), fontSize: 10)),
        ),
      ]);
    }
    if (type == 'image') return ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(url, width: 220, fit: BoxFit.cover));
    if (type == 'video') return SizedBox(width: 230, child: _ChatVideo(url: url));
    if (type == 'audio') {
      return _ChatAudio(
        url: url,
        durationMs: (message['media_duration_ms'] as num?)?.toInt(),
      );
    }
    return Text((message['message'] ?? '').toString(), style: const TextStyle(color: Colors.white));
  }

  @override
  Widget build(BuildContext context) {
    final uid = _db.auth.currentUser?.id;
    return Scaffold(
      backgroundColor: ZoonlTheme.background,
      appBar: AppBar(
        backgroundColor: const Color(0xFFEFE5FF),
        foregroundColor: const Color(0xFF50366F),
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
                    style: const TextStyle(fontSize: 10, color: Color(0xFF8C78A5)),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_isFriend) ...[
            IconButton(
              tooltip: 'Audio call',
              onPressed: () => _startCall('audio'),
              icon: const Icon(Icons.call),
            ),
            IconButton(
              tooltip: 'Video call',
              onPressed: () => _startCall('video'),
              icon: const Icon(Icons.videocam),
            ),
          ],
        ],
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF7F0FF), Color(0xFFE8F8FF), Color(0xFFFFF0F5)],
          ),
        ),
        child: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                final mine = message['sender_id'] == uid;
                final avatarUrl = mine ? _myAvatar : widget.peerAvatar;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (!mine) ...[
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: const Color(0xFFDCCCF7),
                          backgroundImage: avatarUrl != null && avatarUrl.startsWith('http') ? NetworkImage(avatarUrl) : null,
                          child: avatarUrl == null || !avatarUrl.startsWith('http')
                              ? const Icon(Icons.person, size: 17, color: Color(0xFF6C5793)) : null,
                        ),
                        const SizedBox(width: 7),
                      ],
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .72),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: mine
                                  ? const [Color(0xFF497F8A), Color(0xFF5575A5)]
                                  : const [Color(0xFF7055A5), Color(0xFF8066B5)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(17),
                              topRight: const Radius.circular(17),
                              bottomLeft: Radius.circular(mine ? 17 : 5),
                              bottomRight: Radius.circular(mine ? 5 : 17),
                            ),
                            border: Border.all(color: const Color(0xFFD9C7F4), width: .8),
                            boxShadow: const [
                              BoxShadow(color: Color(0x22765AA8), blurRadius: 8, offset: Offset(0, 3)),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              _mediaContent(message),
                              if (mine)
                                Text(
                                  message['read_at'] != null
                                      ? 'Read'
                                      : message['delivered_at'] != null
                                          ? 'Delivered'
                                          : 'Sent',
                                  style: const TextStyle(color: Colors.white70, fontSize: 9),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (mine) ...[
                        const SizedBox(width: 7),
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: const Color(0xFFDCCCF7),
                          backgroundImage: avatarUrl != null && avatarUrl.startsWith('http') ? NetworkImage(avatarUrl) : null,
                          child: avatarUrl == null || !avatarUrl.startsWith('http')
                              ? const Icon(Icons.person, size: 17, color: Color(0xFF6C5793)) : null,
                        ),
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
                    icon: const Icon(Icons.attach_file, color: Color(0xFF684B91)),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _text,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Message...',
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _sending ? null : _toggleVoiceNote,
                    tooltip: _recording ? 'Stop and send voice note' : 'Record voice note',
                    icon: Icon(_recording ? Icons.stop_circle : Icons.mic_none, color: _recording ? Colors.red : const Color(0xFF684B91)),
                  ),
                  IconButton(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send, color: Color(0xFF684B91)),
                  ),
                ],
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }
}


class _ChatAudio extends StatefulWidget {
  final String url;
  final int? durationMs;
  const _ChatAudio({required this.url, this.durationMs});
  @override
  State<_ChatAudio> createState() => _ChatAudioState();
}

class _ChatAudioState extends State<_ChatAudio> {
  late final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _stateSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  bool _playing = false;
  bool _loading = true;
  String? _error;
  Duration _position = Duration.zero;
  Duration? _duration;

  @override
  void initState() {
    super.initState();
    _stateSubscription = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _playing = state.playing;
        if (state.processingState == ProcessingState.completed) {
          _position = Duration.zero;
        }
      });
    });
    _durationSubscription = _player.durationStream.listen((value) {
      if (mounted && value != null) setState(() => _duration = value);
    });
    _positionSubscription = _player.positionStream.listen((value) {
      if (mounted) setState(() => _position = value);
    });
    _prepare();
  }

  Future<void> _prepare() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      await _player.stop();
      final duration = await _player.setUrl(widget.url);
      if (!mounted) return;
      setState(() {
        _duration = duration ?? (widget.durationMs == null
            ? null
            : Duration(milliseconds: widget.durationMs!));
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _error = 'Voice note unavailable';
      });
    }
  }

  String _time(Duration value) {
    final seconds = value.inSeconds;
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    final padded = remainder < 10 ? '0$remainder' : '$remainder';
    return '$minutes:$padded';
  }

  Future<void> _toggle() async {
    if (_loading || _error != null) return;
    try {
      if (_playing) {
        await _player.pause();
      } else {
        if (_player.processingState == ProcessingState.completed) {
          await _player.seek(Duration.zero);
        }
        await _player.play();
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not play voice note');
    }
  }

  @override
  void dispose() {
    _stateSubscription?.cancel();
    _durationSubscription?.cancel();
    _positionSubscription?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _duration ??
        (widget.durationMs == null ? Duration.zero : Duration(milliseconds: widget.durationMs!));
    final totalMs = total.inMilliseconds;
    final progress = totalMs <= 0
        ? 0.0
        : (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final bars = <double>[8, 14, 10, 20, 13, 24, 16, 11, 21, 15, 25, 12, 18, 9, 22, 14, 19, 10, 23, 13];
    return SizedBox(
      width: 250,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _loading || _error != null ? null : _toggle,
            icon: _loading
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(_playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
                    size: 34, color: const Color(0xFFFFD98A)),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _error ?? 'Voice note',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    for (var i = 0; i < bars.length; i++)
                      Container(
                        width: 3,
                        height: bars[i],
                        decoration: BoxDecoration(
                          color: i / bars.length <= progress
                              ? const Color(0xFFFFD98A)
                              : Colors.white54,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_time(_position),
                        style: const TextStyle(color: Colors.white70, fontSize: 10)),
                    Text(_time(total),
                        style: const TextStyle(color: Colors.white70, fontSize: 10)),
                  ],
                ),
                if (totalMs > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                        overlayShape: SliderComponentShape.noOverlay,
                        activeTrackColor: const Color(0xFFFFD98A),
                        inactiveTrackColor: Colors.white24,
                        thumbColor: const Color(0xFFFFD98A),
                      ),
                      child: Slider(
                        min: 0,
                        max: totalMs.toDouble(),
                        value: _position.inMilliseconds.clamp(0, totalMs).toDouble(),
                        onChanged: _loading || _error != null
                            ? null
                            : (value) => _player.seek(Duration(milliseconds: value.round())),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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


class PrivateCallListener extends StatefulWidget {
  final Widget child;
  const PrivateCallListener({super.key, required this.child});

  @override
  State<PrivateCallListener> createState() => _PrivateCallListenerState();
}

class _PrivateCallListenerState extends State<PrivateCallListener> with WidgetsBindingObserver {
  final SupabaseClient _db = Supabase.instance.client;
  final Set<String> _handledCallIds = {};
  RealtimeChannel? _callChannel;
  StreamSubscription<AuthState>? _authSubscription;
  String? _activeUid;
  bool _showingCallDialog = false;
  String? _activeCallId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attach(_db.auth.currentUser?.id);
    _authSubscription = _db.auth.onAuthStateChange.listen((state) {
      unawaited(_attach(state.session?.user.id));
    });
  }

  Future<void> _attach(String? uid) async {
    if (_activeUid == uid) {
      if (uid != null) unawaited(_loadPendingCalls(uid));
      return;
    }
    _activeUid = uid;
    final previous = _callChannel;
    _callChannel = null;
    if (previous != null) {
      try { await _db.removeChannel(previous); } catch (_) {}
    }
    if (uid == null || !mounted) return;

    _callChannel = _db.channel('global-private-calls-$uid')
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'private_call_requests',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'callee_id',
          value: uid,
        ),
        callback: (payload) {
          final row = Map<String, dynamic>.from(payload.newRecord);
          if (row['call_status'] == 'ringing') {
            unawaited(_handleIncomingCall(row, uid));
          }
        },
      )
      ..subscribe();
    unawaited(_loadPendingCalls(uid));
  }

  Future<void> _loadPendingCalls(String uid) async {
    try {
      final rows = await _db.from('private_call_requests')
          .select('id,caller_id,callee_id,call_status,call_type')
          .eq('callee_id', uid)
          .eq('call_status', 'ringing')
          .order('created_at', ascending: false)
          .limit(5);
      for (final raw in rows) {
        if (!mounted) return;
        await _handleIncomingCall(Map<String, dynamic>.from(raw), uid);
      }
    } catch (_) {}
  }

  Future<void> _handleIncomingCall(Map<String, dynamic> call, String uid) async {
    final callId = (call['id'] ?? '').toString();
    final callerId = (call['caller_id'] ?? '').toString();
    if (!mounted || callId.isEmpty || callerId.isEmpty ||
        call['call_status'] != 'ringing' || !_handledCallIds.add(callId)) return;
    if (_showingCallDialog || _activeCallId != null) {
      try {
        await _db.from('private_call_requests').update({
          'call_status': 'unreachable',
          'ended_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', callId).eq('callee_id', uid).eq('call_status', 'ringing');
      } catch (_) {}
      return;
    }

    _showingCallDialog = true;
    var callerName = 'ZOONL User';
    try {
      final publicProfile = await _db.from('user_public_profiles')
          .select('display_name,username')
          .eq('user_id', callerId)
          .maybeSingle();
      callerName = (publicProfile?['display_name'] ??
          publicProfile?['username'] ?? callerName).toString();
    } catch (_) {}

    if (!mounted) {
      _showingCallDialog = false;
      return;
    }
    final video = call['call_type'] == 'video';
    bool? answer;
    try {
      try { await FlutterRingtonePlayer().playRingtone(volume: 1.0); } catch (_) {}
      answer = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFF8F3FF),
        title: Text(video ? 'Incoming video call' : 'Incoming audio call',
          style: const TextStyle(color: Color(0xFF49366F), fontWeight: FontWeight.w900)),
        content: Text('$callerName is calling you.',
          style: const TextStyle(color: Color(0xFF51476A))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('DECLINE')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ANSWER')),
        ],
      ),
      );
    } finally {
      try { await FlutterRingtonePlayer().stop(); } catch (_) {}
    }
    _showingCallDialog = false;
    if (!mounted) return;

    try {
      final latest = await _db.from('private_call_requests')
          .select('call_status')
          .eq('id', callId)
          .eq('callee_id', uid)
          .maybeSingle();
      if (latest?['call_status'] != 'ringing') return;

      final updated = await _db.from('private_call_requests').update({
        'call_status': answer == true ? 'accepted' : 'rejected',
        if (answer == true) 'answered_at': DateTime.now().toUtc().toIso8601String(),
        if (answer != true) 'ended_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', callId).eq('callee_id', uid).eq('call_status', 'ringing')
        .select('id').maybeSingle();
      if (answer == true && updated != null && mounted) {
        _activeCallId = callId;
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => _PrivateCallScreen(
            callId: callId,
            peerName: callerName,
            callType: video ? 'video' : 'audio',
          ),
        ));
        _activeCallId = null;
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not answer this call.')),
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _activeUid != null) {
      unawaited(_loadPendingCalls(_activeUid!));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    final channel = _callChannel;
    if (channel != null) unawaited(_db.removeChannel(channel));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _PrivateCallScreen extends StatefulWidget {
  final String callId;
  final String peerName;
  final String callType;
  const _PrivateCallScreen({required this.callId, required this.peerName, required this.callType});
  @override
  State<_PrivateCallScreen> createState() => _PrivateCallScreenState();
}

class _PrivateCallScreenState extends State<_PrivateCallScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  Room? _room;
  RealtimeChannel? _callStateChannel;
  bool _connecting = true;
  bool _ending = false;
  String? _error;
  bool _muted = false;
  bool _cameraOn = true;
  bool _frontCamera = true;

  @override
  void initState() { super.initState(); _watchCallStatus(); _connect(); }

  void _watchCallStatus() {
    _callStateChannel = _db.channel('private-call-state-${widget.callId}')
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
          if (['ended', 'rejected', 'missed', 'unreachable'].contains(status)) {
            unawaited(_closeFromRemote());
          }
        },
      )
      ..subscribe();
  }

  Future<void> _closeFromRemote() async {
    if (_ending || !mounted || _error != null) return;
    _ending = true;
    await _room?.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _connect() async {
    try {
      final response = await _db.functions.invoke('private-call-token', body: {'call_id': widget.callId});
      if (response.status < 200 || response.status >= 300) throw Exception('Call authorization failed');
      final data = Map<String,dynamic>.from(response.data as Map);
      final room = Room();
      _room = room;
      room.addListener(_changed);
      await room.connect(data['url'] as String, data['token'] as String,
        roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true));
      await room.localParticipant?.setMicrophoneEnabled(true);
      if (widget.callType == 'video') {
        final permission = await Permission.camera.request();
        if (!permission.isGranted) throw Exception('Camera permission is required for video calls');
        await room.localParticipant?.setCameraEnabled(true);
      }
      if (mounted) setState(() { _connecting = false; _error = null; });
    } catch (error) {
      final detail = error.toString().toLowerCase();
      final message = detail.contains('server configuration incomplete')
          ? 'The private-call service needs its LiveKit configuration checked.'
          : detail.contains('friends only')
              ? 'Private calls are available to friends only.'
              : detail.contains('unauthorized')
                  ? 'Please sign in again before starting a call.'
                  : 'Call connection failed. Check your network and microphone or camera permission.';
      if (mounted) setState(() { _connecting = false; _error = message; });
      try {
        await _db.from('private_call_requests').update({
          'call_status': 'unreachable',
          'ended_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', widget.callId).eq('call_status', 'accepted');
      } catch (_) {}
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

  Future<void> _switchCamera() async {
    final track = _localVideo();
    if (track is! LocalVideoTrack) return;
    try {
      await track.setCameraPosition(_frontCamera ? CameraPosition.back : CameraPosition.front);
      if (mounted) setState(() => _frontCamera = !_frontCamera);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not switch camera on this device.')));
    }
  }

  Future<void> _end() async {
    if (_ending) return;
    _ending = true;
    try {
      await _db.from('private_call_requests').update({
        'call_status': 'ended',
        'ended_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', widget.callId);
    } catch (_) {}
    await _room?.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _room?.removeListener(_changed);
    _room?.disconnect();
    final channel = _callStateChannel;
    if (channel != null) unawaited(_db.removeChannel(channel));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remote = _remoteVideo();
    final local = _localVideo();
    return Scaffold(
      backgroundColor: const Color(0xFFEFE5FA),
      appBar: AppBar(title: Text(widget.callType == 'video' ? 'Video call' : 'Audio call')),
      body: Stack(children: [
        Positioned.fill(child: Container(
          color: const Color(0xFF8B72AA),
          child: widget.callType == 'video' && remote != null
            ? VideoTrackRenderer(remote)
            : Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircleAvatar(radius: 48, child: Icon(Icons.person, size: 52)),
                const SizedBox(height: 12),
                Text(widget.peerName, style: const TextStyle(color: Color(0xFF50366F), fontSize: 20, fontWeight: FontWeight.w800)),
                Text(_connecting ? 'Connecting…' : _error ?? 'Connected', style: const TextStyle(color: Color(0xFF5E4A78))),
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
            const SizedBox(width:18),
            IconButton.filled(onPressed:_switchCamera,icon:const Icon(Icons.cameraswitch_rounded)),
          ],
          const SizedBox(width:18),
          IconButton.filled(onPressed:_end,style:IconButton.styleFrom(backgroundColor:Colors.red),icon:const Icon(Icons.call_end)),
        ])),
      ]),
    );
  }
}
