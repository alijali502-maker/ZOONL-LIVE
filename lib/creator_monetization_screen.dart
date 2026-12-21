import 'package:flutter/material.dart';
import 'core/backend.dart';

class CreatorMonetizationScreen extends StatefulWidget {
  const CreatorMonetizationScreen({super.key});
  @override State<CreatorMonetizationScreen> createState() => _CreatorMonetizationScreenState();
}

class _CreatorMonetizationScreenState extends State<CreatorMonetizationScreen> {
  bool loading = true, busy = false, owner = false, enabled = true;
  String? error;
  Map<String,dynamic> settings = {}, metrics = {}, account = {};
  Map<String,dynamic>? application;
  List<Map<String,dynamic>> ledger = [], applications = [], batches = [];
  final followers = TextEditingController(), views = TextEditingController(), likes = TextEditingController();
  final creatorShare = TextEditingController(), zoonlShare = TextEditingController(), minimumPayout = TextEditingController(), note = TextEditingController();
  Map<String,dynamic> map(dynamic v) => v is Map ? Map<String,dynamic>.from(v) : <String,dynamic>{};
  List<Map<String,dynamic>> rows(dynamic v) => v is List ? v.map(map).toList() : <Map<String,dynamic>>[];
  int n(dynamic v) => (v as num?)?.toInt() ?? 0;
  double d(dynamic v) => (v as num?)?.toDouble() ?? 0;
  @override void initState(){super.initState(); load();}
  @override void dispose(){followers.dispose();views.dispose();likes.dispose();creatorShare.dispose();zoonlShare.dispose();minimumPayout.dispose();note.dispose();super.dispose();}
  void toast(String s){if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Future<void> load() async {
    if(mounted)setState((){loading=true;error=null;});
    try {
      final db=Backend.client; final uid=db.auth.currentUser?.id; if(uid==null) throw StateError('Sign in required.');
      final own=await Backend.isZoonlOwner();
      final s=map(await db.from('creator_monetization_settings').select().eq('id',1).single());
      final m=map(await db.from('creator_monetization_metric_snapshots').select().eq('creator_user_id',uid).maybeSingle());
      final a=map(await db.from('creator_monetization_accounts').select().eq('creator_user_id',uid).maybeSingle());
      final apps=rows(await db.from('creator_monetization_applications').select('id,status,followers_at_application,valid_views_at_application,valid_likes_at_application,creator_note,review_note,created_at').eq('creator_user_id',uid).order('created_at',ascending:false).limit(1));
      final l=rows(await db.from('creator_earnings_ledger').select('id,amount,currency,entry_type,status,description,created_at').eq('creator_user_id',uid).order('created_at',ascending:false).limit(100));
      var aa=<Map<String,dynamic>>[], bb=<Map<String,dynamic>>[];
      if(own){
        aa=rows(await db.from('creator_monetization_applications').select('id,creator_user_id,status,followers_at_application,valid_views_at_application,valid_likes_at_application,creator_note,created_at').order('created_at',ascending:false).limit(200));
        bb=rows(await db.from('creator_google_revenue_batches').select('id,source_reference,reporting_period_start,reporting_period_end,currency,gross_revenue,adjustments,eligible_net_revenue,creator_pool_amount,zoonl_share_amount,status').order('received_at',ascending:false).limit(100));
      }
      if(!mounted)return; setState((){owner=own;settings=s;metrics=m;account=a;application=apps.isEmpty?null:apps.first;ledger=l;applications=aa;batches=bb;
        followers.text=n(s['minimum_followers']).toString();views.text=n(s['minimum_valid_views']).toString();likes.text=n(s['minimum_valid_likes']).toString();
        creatorShare.text=d(s['creator_share_percent']).toStringAsFixed(2);zoonlShare.text=d(s['zoonl_share_percent']).toStringAsFixed(2);
        minimumPayout.text=s['minimum_payout']==null?'':d(s['minimum_payout']).toStringAsFixed(2);enabled=s['applications_enabled']==true;loading=false;});
    } catch(e){if(mounted)setState((){error=e.toString();loading=false;});}
  }
  Future<void> submit() async {setState(()=>busy=true);try{await Backend.client.rpc('submit_creator_monetization_application',params:{'p_creator_note':note.text.trim()});note.clear();toast('Application submitted for Owner review.');await load();}catch(e){toast('Application failed: '+e.toString());}finally{if(mounted)setState(()=>busy=false);}}
  Future<void> saveSettings() async {
    final f=int.tryParse(followers.text),v=int.tryParse(views.text),l=int.tryParse(likes.text),c=double.tryParse(creatorShare.text),z=double.tryParse(zoonlShare.text);
    final p=minimumPayout.text.trim().isEmpty?null:double.tryParse(minimumPayout.text);
    if(f==null||v==null||l==null||c==null||z==null||(minimumPayout.text.trim().isNotEmpty&&p==null)||(c+z-100).abs()>.001){toast('Invalid values. Shares must total exactly 100%.');return;}
    setState(()=>busy=true);try{await Backend.client.rpc('owner_update_creator_monetization_settings',params:{'p_minimum_followers':f,'p_minimum_valid_views':v,'p_minimum_valid_likes':l,'p_creator_share_percent':c,'p_zoonl_share_percent':z,'p_minimum_payout':p,'p_payout_currency':(settings['payout_currency']??'USD').toString(),'p_applications_enabled':enabled});toast('Settings saved.');await load();}catch(e){toast('Save failed: '+e.toString());}finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> refreshMetrics() async {
    setState(() => busy = true);
    try {
      final today = DateTime.now().toUtc();
      final start = DateTime.utc(today.year, today.month, 1);
      final response = await Backend.client.functions.invoke(
        'creator-monetization-owner',
        body: {
          'action': 'refresh_metrics',
          'period_start': start.toIso8601String().substring(0, 10),
          'period_end': today.toIso8601String().substring(0, 10),
        },
      );
      toast('Creator metrics refreshed: ${response.data}');
      await load();
    } catch (e) {
      toast('Metrics refresh failed: ' + e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verifyBatch(String id) async {
    setState(() => busy = true);
    try {
      final response = await Backend.client.rpc(
        'owner_verify_creator_google_revenue_batch',
        params: {'p_batch_id': id, 'p_note': 'Owner verified against Google revenue records.'},
      );
      toast('Google revenue batch verified: ' + response.toString());
      await load();
    } catch (e) {
      toast('Verification failed: ' + e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> allocateBatch(String id) async {
    setState(() => busy = true);
    try {
      final response = await Backend.client.functions.invoke(
        'creator-monetization-owner',
        body: {'action': 'allocate_batch', 'batch_id': id},
      );
      toast('Revenue batch allocation: ' + response.data.toString());
      await load();
    } catch (e) {
      toast('Allocation failed: ' + e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> review(String id,String decision) async {
    final ctl=TextEditingController();final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(decision.toUpperCase()),content:TextField(controller:ctl,maxLines:3,decoration:const InputDecoration(labelText:'Owner review note')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('CANCEL')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('CONFIRM'))]));
    if(ok!=true){ctl.dispose();return;}setState(()=>busy=true);try{await Backend.client.rpc('owner_review_creator_monetization_application',params:{'p_application_id':id,'p_decision':decision,'p_review_note':ctl.text.trim()});toast('Application updated.');await load();}catch(e){toast('Review failed: '+e.toString());}finally{ctl.dispose();if(mounted)setState(()=>busy=false);}
  }
  Widget card(Widget child)=>Card(elevation:0,color:Colors.white,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:const BorderSide(color:Color(0xFFE7DDF1))),child:Padding(padding:const EdgeInsets.all(14),child:child));
  Widget section(String s)=>Padding(padding:const EdgeInsets.only(top:16,bottom:7),child:Text(s,style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF51386B),fontSize:15)));
  Widget metric(String title,int value,int target,String daily)=>card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontWeight:FontWeight.w800)),Text(value.toString()+' / '+target.toString(),style:const TextStyle(fontSize:20,fontWeight:FontWeight.w900,color:Color(0xFF8050C5))),const SizedBox(height:6),LinearProgressIndicator(value:target<=0?1:(value/target).clamp(0.0,1.0),minHeight:7),const SizedBox(height:5),Text(value>=target?'Requirement reached':(target-value).toString()+' remaining',style:const TextStyle(fontSize:11)),Text(daily,style:const TextStyle(fontSize:10,color:Color(0xFF93889B)))]));
  @override Widget build(BuildContext context)=>Scaffold(backgroundColor:const Color(0xFFF7F2FC),appBar:AppBar(title:Text(owner?'Creator Monetization Control':'Creator Monetization'),backgroundColor:Colors.white,foregroundColor:const Color(0xFF3D2B52),actions:[IconButton(onPressed:loading||busy?null:load,icon:const Icon(Icons.refresh))]),body:loading?const Center(child:CircularProgressIndicator()):error!=null?Center(child:Text(error!)):AbsorbPointer(absorbing:busy,child:ListView(padding:const EdgeInsets.all(14),children:owner?ownerView():creatorView())));
  List<Widget> creatorView(){
    final f=n(metrics['followers_count']),v=n(metrics['valid_views_count']),l=n(metrics['valid_likes_count']);
    final eligible=f>=n(settings['minimum_followers'])&&v>=n(settings['minimum_valid_views'])&&l>=n(settings['minimum_valid_likes']);
    final status=(account['status']??'not_monetized').toString();final pending=application?['status']=='pending';
    final avail=ledger.where((r)=>r['status']=='available'&&r['entry_type']=='creator_revenue_share').fold<double>(0,(s,r)=>s+d(r['amount']));
    final pend=ledger.where((r)=>r['status']=='pending'&&r['entry_type']=='creator_revenue_share').fold<double>(0,(s,r)=>s+d(r['amount']));
    return [card(const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('CREATOR PROGRAM',style:TextStyle(color:Color(0xFF8B5CF6),fontWeight:FontWeight.w900)),SizedBox(height:5),Text('Earn from verified activity',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),SizedBox(height:6),Text('Owner approval is required. Metrics are server-validated. Earnings depend on actual eligible Google revenue and are not guaranteed.',style:TextStyle(fontSize:12,color:Color(0xFF786D84)))])),
      section('Eligibility progress'),metric('Followers',f,n(settings['minimum_followers']),'Today: '+n(metrics['daily_new_followers']).toString()+' new followers'),metric('Valid views',v,n(settings['minimum_valid_views']),'Today: '+n(metrics['daily_valid_views']).toString()+' valid views'),metric('Valid likes',l,n(settings['minimum_valid_likes']),'Today: '+n(metrics['daily_valid_likes']).toString()+' valid likes'),
      section('Creator earnings'),Row(children:[Expanded(child:card(Text('Available\nUSD '+avail.toStringAsFixed(2),style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF238A71))))),const SizedBox(width:8),Expanded(child:card(Text('Pending\nUSD '+pend.toStringAsFixed(2),style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF8050C5)))))]),
      section('Application'),card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(application==null?'No application submitted':'Status: '+application!['status'].toString().toUpperCase(),style:const TextStyle(fontWeight:FontWeight.w900)),if((application?['review_note']??'').toString().isNotEmpty)Text('Owner note: '+application!['review_note'].toString()),if(eligible&&!pending&&status!='active'&&settings['applications_enabled']==true)...[TextField(controller:note,maxLines:2,decoration:const InputDecoration(labelText:'Optional note for Owner')),const SizedBox(height:8),FilledButton.icon(onPressed:submit,icon:const Icon(Icons.send),label:const Text('REQUEST MONETIZATION'))]else if(!eligible)const Text('Meet all three requirements to unlock the application.')else if(settings['applications_enabled']!=true)const Text('Applications are temporarily closed by Owner.')])),
      section('Earnings ledger'),if(ledger.isEmpty)card(const Text('No creator revenue has been allocated yet.'))else ...ledger.map((r)=>card(ListTile(contentPadding:EdgeInsets.zero,title:Text((r['description']??r['entry_type']??'Creator earnings').toString()),subtitle:Text(r['status'].toString()),trailing:Text(r['currency'].toString()+' '+d(r['amount']).toStringAsFixed(2))))),
    ];
  }
  List<Widget> ownerView(){
    final pool=batches.fold<double>(0,(s,r)=>s+d(r['creator_pool_amount']));final retained=batches.fold<double>(0,(s,r)=>s+d(r['zoonl_share_amount']));
    return [card(const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('OWNER CONTROL',style:TextStyle(color:Color(0xFF8B5CF6),fontWeight:FontWeight.w900)),SizedBox(height:5),Text('Creator program and Google revenue oversight',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),SizedBox(height:6),Text('Only verified Google revenue batches may be allocated. Never enter estimated or fabricated revenue.',style:TextStyle(fontSize:12,color:Color(0xFF786D84)))])),
      section('Revenue overview'),Row(children:[Expanded(child:card(Text('Creator pool\nUSD '+pool.toStringAsFixed(2),style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF238A71))))),const SizedBox(width:8),Expanded(child:card(Text('ZOONL share\nUSD '+retained.toStringAsFixed(2),style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF8050C5)))))]),
      section('Google AdMob connection'),card(const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('SERVER REVENUE FEED NOT CONNECTED',style:TextStyle(fontWeight:FontWeight.w900,color:Colors.deepOrange)),SizedBox(height:6),Text('No AdMob reporting ingestion function is deployed yet. Connect the AdMob API on a trusted server using OAuth credentials stored as server secrets. Never place Google credentials in Flutter.',style:TextStyle(fontSize:12,color:Color(0xFF786D84)))])),
      SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:refreshMetrics,icon:const Icon(Icons.sync),label:const Text('REFRESH CREATOR METRICS FOR THIS MONTH'))),
      section('Program settings'),card(Column(children:[for(final e in <MapEntry<String,TextEditingController>>[MapEntry('Minimum followers',followers),MapEntry('Minimum valid views',views),MapEntry('Minimum valid likes',likes),MapEntry('Creator share (%)',creatorShare),MapEntry('ZOONL share (%)',zoonlShare),MapEntry('Minimum payout (USD)',minimumPayout)])Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:e.value,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:e.key,border:const OutlineInputBorder()))),SwitchListTile(contentPadding:EdgeInsets.zero,value:enabled,onChanged:(v)=>setState(()=>enabled=v),title:const Text('Accept new applications')),const Align(alignment:Alignment.centerLeft,child:Text('Creator and ZOONL shares must total exactly 100%.',style:TextStyle(fontSize:11))),const SizedBox(height:8),SizedBox(width:double.infinity,child:FilledButton(onPressed:saveSettings,child:const Text('SAVE SETTINGS')))])),
      section('Creator applications'),if(applications.isEmpty)card(const Text('No creator applications yet.'))else ...applications.map((a)=>card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Creator: '+a['creator_user_id'].toString(),style:const TextStyle(fontWeight:FontWeight.w900)),Text('Followers '+a['followers_at_application'].toString()+' • Views '+a['valid_views_at_application'].toString()+' • Likes '+a['valid_likes_at_application'].toString()),Text('Status: '+a['status'].toString()),if((a['creator_note']??'').toString().isNotEmpty)Text('Note: '+a['creator_note'].toString()),if(a['status']=='pending')Wrap(spacing:8,children:[FilledButton(onPressed:()=>review(a['id'].toString(),'approved'),child:const Text('APPROVE')),OutlinedButton(onPressed:()=>review(a['id'].toString(),'rejected'),child:const Text('REJECT'))])else if(a['status']=='approved')Wrap(spacing:8,children:[OutlinedButton(onPressed:()=>review(a['id'].toString(),'paused'),child:const Text('PAUSE')),OutlinedButton(onPressed:()=>review(a['id'].toString(),'disabled'),child:const Text('DISABLE'))])else if(a['status']=='paused')OutlinedButton(onPressed:()=>review(a['id'].toString(),'approved'),child:const Text('RESUME'))]))),
      section('Google revenue batches'),if(batches.isEmpty)card(const Text('No AdMob revenue batches received.'))else ...batches.map((b)=>card(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(b['reporting_period_start'].toString()+' to '+b['reporting_period_end'].toString(),style:const TextStyle(fontWeight:FontWeight.w900)),Text('Gross: '+b['currency'].toString()+' '+d(b['gross_revenue']).toStringAsFixed(2)+' • Adjustments: '+d(b['adjustments']).toStringAsFixed(2)),Text('Status: '+b['status'].toString()+' • Eligible net: '+d(b['eligible_net_revenue']).toStringAsFixed(2)),Text('Creator pool: '+d(b['creator_pool_amount']).toStringAsFixed(2)+' • ZOONL: '+d(b['zoonl_share_amount']).toStringAsFixed(2)),Text('Reference: '+b['source_reference'].toString(),style:const TextStyle(fontSize:10)),if(b['status']=='pending')FilledButton(onPressed:()=>verifyBatch(b['id'].toString()),child:const Text('VERIFY GOOGLE REVENUE'))else if(b['status']=='verified')FilledButton(onPressed:()=>allocateBatch(b['id'].toString()),child:const Text('ALLOCATE VERIFIED BATCH'))]))),
    ];
  }
}