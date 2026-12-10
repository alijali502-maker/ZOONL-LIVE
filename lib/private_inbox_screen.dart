import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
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

class _PrivateChatScreenState extends State<PrivateChatScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  final TextEditingController _text = TextEditingController();
  final ScrollController _scroll = ScrollController();
  List<Map<String, dynamic>> _messages = [];
  bool _sending = false;
  bool _online = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _load();
    _loadPresence();
    _channel = _db.channel('chat-${_db.auth.currentUser?.id}-${widget.peerId}')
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
    if (_channel != null) _db.removeChannel(_channel!);
    super.dispose();
  }

  Future<void> _loadPresence() async {
    try {
      final p = await _db.from('user_presence').select('is_online').eq('user_id', widget.peerId).maybeSingle();
      if (mounted) setState(() => _online = p?['is_online'] == true);
    } catch (_) {}
  }

  Future<void> _load({bool silent = false}) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final rows = await _db.from('private_messages').select('id,sender_id,receiver_id,message,message_type,created_at,is_read,delivered_at,read_at')
        .or('and(sender_id.eq.$uid,receiver_id.eq.${widget.peerId}),and(sender_id.eq.${widget.peerId},receiver_id.eq.$uid)')
        .order('created_at');
      if (!mounted) return;
      setState(() => _messages = (rows as List).map((e) => Map<String,dynamic>.from(e)).toList());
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

  @override
  Widget build(BuildContext context) {
    final uid = _db.auth.currentUser?.id;
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          CircleAvatar(backgroundImage: widget.peerAvatar != null ? NetworkImage(widget.peerAvatar!) : null,child: widget.peerAvatar == null ? const Icon(Icons.person) : null),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(widget.peerName,style:const TextStyle(fontSize:15)),
            Text('ID: ${widget.peerZoonlId} • ${_online ? 'Online' : 'Offline'}',style:const TextStyle(fontSize:10,color:Colors.white70)),
          ])),
        ]),
        actions: [
          IconButton(tooltip:'Audio call',onPressed:null,icon:const Icon(Icons.call)),
          IconButton(tooltip:'Video call',onPressed:null,icon:const Icon(Icons.videocam)),
        ],
      ),
      body: Column(children:[
        Expanded(child: ListView.builder(controller:_scroll,padding:const EdgeInsets.all(12),itemCount:_messages.length,itemBuilder:(context,index){
          final m=_messages[index]; final mine=m['sender_id']==uid;
          return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,child:Container(
            margin:const EdgeInsets.symmetric(vertical:4),padding:const EdgeInsets.symmetric(horizontal:13,vertical:9),
            constraints:BoxConstraints(maxWidth:MediaQuery.of(context).size.width*.78),
            decoration:BoxDecoration(color:mine?const Color(0xFF476B82):const Color(0xFF293B4A),borderRadius:BorderRadius.circular(17)),
            child:Column(crossAxisAlignment:CrossAxisAlignment.end,children:[
              Text((m['message']??'').toString(),style:const TextStyle(color:Colors.white)),
              if(mine) Text(m['read_at']!=null?'Read':m['delivered_at']!=null?'Delivered':'Sent',style:const TextStyle(color:Colors.white60,fontSize:9)),
            ]),
          );
        })),
        SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(8,6,8,8),child:Row(children:[
          IconButton(onPressed:null,tooltip:'Attach photo or video',icon:const Icon(Icons.attach_file)),
          Expanded(child:TextField(controller:_text,minLines:1,maxLines:4,textInputAction:TextInputAction.send,onSubmitted:(_)=>_send(),decoration:InputDecoration(hintText:'Message...',filled:true,border:OutlineInputBorder(borderRadius:BorderRadius.circular(24),borderSide:BorderSide.none)))),
          IconButton(onPressed:null,tooltip:'Record voice note',icon:const Icon(Icons.mic_none)),
          IconButton(onPressed:_sending?null:_send,icon:_sending?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.send)),
        ]))),
      ]),
    );
  }
}
