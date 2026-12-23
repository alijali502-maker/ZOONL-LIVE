import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'public_user_profile_screen.dart';

class RoomManagementCenterScreen extends StatefulWidget {
  const RoomManagementCenterScreen({super.key});
  @override
  State<RoomManagementCenterScreen> createState()=>_RoomManagementCenterScreenState();
}
class _RoomManagementCenterScreenState extends State<RoomManagementCenterScreen> with SingleTickerProviderStateMixin {
  final db=Supabase.instance.client;
  late final TabController tabs=TabController(length:5,vsync:this);
  bool loading=true; String? error;
  List<Map<String,dynamic>> blacklist=[], incoming=[], admins=[], kicked=[], invitations=[];
  String get uid=>db.auth.currentUser?.id??'';
  @override void initState(){super.initState();_load();}
  @override void dispose(){tabs.dispose();super.dispose();}
  Future<void> _load() async {
    setState(()=>loading=true);
    try {
      final owned=List<Map<String,dynamic>>.from(await db.from('live_rooms').select('id,room_name').eq('owner_id',uid).order('created_at',ascending:false).limit(100));
      final roomIds=owned.map((r)=>r['id'].toString()).toList();
      List<Map<String,dynamic>> restrictions=[];
      List<Map<String,dynamic>> roles=[];
      if(roomIds.isNotEmpty){
        restrictions=List<Map<String,dynamic>>.from(await db.from('live_room_member_restrictions').select('id,room_id,target_user_id,restriction_type,created_by,created_at,expires_at').inFilter('room_id',roomIds).order('created_at',ascending:false));
        roles=List<Map<String,dynamic>>.from(await db.from('room_moderators').select('room_id,user_id,moderator_role').inFilter('room_id',roomIds));
      }
      final inbound=List<Map<String,dynamic>>.from(await db.from('live_room_member_restrictions').select('id,room_id,created_by,created_at').eq('target_user_id',uid).eq('restriction_type','BLACKLIST').order('created_at',ascending:false));\n      final pending=List<Map<String,dynamic>>.from(await db.from('room_moderator_requests').select('id,room_id,requested_by,target_user_id,moderator_role,status,created_at').eq('target_user_id',uid).eq('status','PENDING').order('created_at',ascending:false));
      final mine=restrictions.where((r)=>r['created_by']==uid&&r['restriction_type']=='BLACKLIST').toList();
      final kicks=restrictions.where((r)=>r['created_by']==uid&&r['restriction_type']=='KICK').toList();
      final ids=<String>{};
      for(final r in [...mine,...kicks,...inbound,...roles,...pending]){final id=(r['target_user_id']??r['created_by']??r['requested_by']??r['user_id']??'').toString();if(id.isNotEmpty&&id!=uid)ids.add(id);}
      final people=ids.isEmpty?<Map<String,dynamic>>[]:List<Map<String,dynamic>>.from(await db.from('user_public_profiles').select('user_id,zoonl_id,username,display_name,avatar_url').inFilter('user_id',ids.toList()));
      final byId={for(final p in people)p['user_id'].toString():p};
      String roomName(dynamic id)=>owned.firstWhere((r)=>r['id'].toString()==id.toString(),orElse:()=>{'room_name':'Live room'})['room_name'].toString();
      Map<String,dynamic> mapRow(Map<String,dynamic> r,String key)=>{...r,'person':byId[(r[key]??'').toString()]??<String,dynamic>{},'room_name':roomName(r['room_id'])};
      if(!mounted)return;
      setState((){
        blacklist=mine.map((r)=>mapRow(r,'target_user_id')).toList();
        kicked=kicks.map((r)=>mapRow(r,'target_user_id')).toList();
        admins=roles.map((r)=>mapRow(r,'user_id')).toList();
        incoming=inbound.map((r)=>{...r,'person':byId[(r['created_by']??'').toString()]??<String,dynamic>{},'room_name':'A Live room'}).toList();\n        invitations=pending.map((r)=>{...r,'person':byId[(r['requested_by']??'').toString()]??<String,dynamic>{},'room_name':roomName(r['room_id'])}).toList();
        loading=false;error=null;
      });
    }catch(e){if(mounted)setState(()=>{error=e.toString();loading=false;});}
  }
  void _notice(String s){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  void _profile(Map<String,dynamic> p){if((p['user_id']??'').toString().isNotEmpty)openZoonlPublicProfile(context,person:p);}
  Future<void> _respondInvitation(Map<String,dynamic> row,bool accept) async {
    try {
      await db.rpc('respond_room_moderator_request',params:{'p_request_id':row['id'],'p_accept':accept});
      await _load();
      _notice(accept?'Room Admin invitation accepted.':'Room Admin invitation rejected.');
    } catch(e) {_notice('Invitation response failed: '+e.toString());}
  }
  Future<void> _unblacklist(Map<String,dynamic> r) async {
    try{await db.rpc('moderate_live_room_member',params:{'p_room_id':r['room_id'],'p_target_user_id':r['target_user_id'],'p_action':'UNBLACKLIST','p_duration_minutes':null,'p_reason':'Removed by room host'});await _load();_notice('User removed from room blacklist.');}
    catch(e){_notice('Unblacklist failed: '+e.toString());}
  }
  Future<void> _removeAdmin(Map<String,dynamic> r) async {
    final p=Map<String,dynamic>.from(r['person'] as Map? ?? {});
    final name=(p['display_name']??p['username']??'this Admin').toString();
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Remove room role?'),content:Text('Remove '+name+' from this room?'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Remove role'))]));
    if(yes!=true)return;
    try{await db.rpc('remove_room_moderator_role',params:{'p_room_id':r['room_id'],'p_target_user_id':r['user_id']});await _load();_notice('Room moderator role removed.');}catch(e){_notice('Role removal failed: '+e.toString());}
  }
  Widget _empty(String s)=>Center(child:Padding(padding:const EdgeInsets.all(24),child:Text(s,textAlign:TextAlign.center,style:const TextStyle(color:Colors.black54))));
  Widget _list(List<Map<String,dynamic>> rows,String subtitle,{bool removable=false,bool admin=false}){
    if(rows.isEmpty)return _empty('Nothing to show here yet.');
    return ListView(children:rows.map((r){
      final p=Map<String,dynamic>.from(r['person'] as Map? ?? {});
      final avatar=(p['avatar_url']??'').toString();
      final name=(p['display_name']??p['username']??'ZOONL User').toString();
      final detail=subtitle.replaceAll('{room}',(r['room_name']??'Live room').toString()).replaceAll('{role}',(r['moderator_role']??'').toString()).replaceAll('{date}',(r['expires_at']??'—').toString());
      return ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:3),
        leading:InkWell(onTap:()=>_profile(p),child:CircleAvatar(radius:24,backgroundImage:avatar.startsWith('http')?NetworkImage(avatar):null,child:avatar.startsWith('http')?null:const Icon(Icons.person))),
        title:Text(name,style:const TextStyle(fontWeight:FontWeight.w700)),
        subtitle:Text(detail+' • ID '+(p['zoonl_id']??'—').toString()),
        trailing:removable?TextButton(onPressed:()=>admin?_removeAdmin(r):_unblacklist(r),child:Text(admin?'Remove':'Unblacklist')):null,
        onTap:()=>_profile(p));
    }).toList());
  }
  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:const Color(0xFFF5F2FA),
    appBar:AppBar(title:const Text('Room Management Center'),backgroundColor:const Color(0xFFF0EAF8),foregroundColor:const Color(0xFF30264A),bottom:TabBar(controller:tabs,isScrollable:true,labelColor:const Color(0xFF7046B5),unselectedLabelColor:Colors.black54,tabs:const[Tab(text:'My blacklist'),Tab(text:'Blacklisted me'),Tab(text:'Room Admins'),Tab(text:'Kicked users'),Tab(text:'Invitations')])),
    body:loading?const Center(child:CircularProgressIndicator()):error!=null?Center(child:Padding(padding:const EdgeInsets.all(20),child:Text('Could not load room records: '+error!))):TabBarView(controller:tabs,children:[
      _list(blacklist,'{room} • BLACKLISTED',removable:true),
      _list(incoming,'Blacklisted you • {room}'),
      _list(admins,'{role} • {room}',removable:true,admin:true),
      _list(kicked,'{room} • Until {date}'),
      invitations.isEmpty?_empty('No pending room Admin invitations.'):ListView(children:invitations.map((r){
        final p=Map<String,dynamic>.from(r['person'] as Map? ?? {});
        final avatar=(p['avatar_url']??'').toString();
        final name=(p['display_name']??p['username']??'Room host').toString();
        return ListTile(
          leading:CircleAvatar(backgroundImage:avatar.startsWith('http')?NetworkImage(avatar):null,child:avatar.startsWith('http')?null:const Icon(Icons.person)),
          title:Text(name,style:const TextStyle(fontWeight:FontWeight.w700)),
          subtitle:Text('Invited as '+(r['moderator_role']??'ADMIN').toString()+' • '+(r['room_name']??'Live room').toString()),
          trailing:Wrap(children:[
            TextButton(onPressed:()=>_respondInvitation(r,false),child:const Text('Reject')),
            FilledButton(onPressed:()=>_respondInvitation(r,true),child:const Text('Accept')),
          ]),
        );
      }).toList()),
    ]),
    floatingActionButton:FloatingActionButton.small(onPressed:_load,child:const Icon(Icons.refresh)));
}
