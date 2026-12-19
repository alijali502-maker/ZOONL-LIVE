import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class OwnerTopupOfferManagerScreen extends StatefulWidget {
  const OwnerTopupOfferManagerScreen({super.key});
  @override
  State<OwnerTopupOfferManagerScreen> createState() => _OwnerTopupOfferManagerScreenState();
}

class _OwnerTopupOfferManagerScreenState extends State<OwnerTopupOfferManagerScreen> {
  final db = Supabase.instance.client;
  final title = TextEditingController(text: 'ZOONL LIVE TOP-UP OFFER');
  final subtitle = TextEditingController(text: 'Recharge more • Get more Coins');
  final min1 = TextEditingController(text: '500000'), pct1 = TextEditingController(text: '3');
  final min2 = TextEditingController(text: '5000000'), pct2 = TextEditingController(text: '5');
  final min3 = TextEditingController(text: '10000000'), pct3 = TextEditingController(text: '6');
  final svipDays = TextEditingController(text: '5'), vvipDays = TextEditingController(text: '5');
  bool enabled = false, home = true, manual = true, agency = true, loading = true, saving = false;
  String? bannerPath, error;
  DateTime? startsAt, endsAt;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { for(final c in [title,subtitle,min1,pct1,min2,pct2,min3,pct3,svipDays,vvipDays]) { c.dispose(); } super.dispose(); }

  Future<void> _load() async {
    try {
      final raw = await db.rpc('get_public_zoonl_topup_offer');
      if (raw is Map) {
        final d = Map<String,dynamic>.from(raw);
        final tiers = (d['tiers'] is List ? d['tiers'] as List : const []).whereType<Map>().toList();
        if (mounted) setState(() {
          enabled=d['is_enabled']==true; bannerPath=d['banner_image_path']?.toString();
          startsAt=d['starts_at']==null?null:DateTime.tryParse(d['starts_at'].toString())?.toLocal();
          endsAt=d['ends_at']==null?null:DateTime.tryParse(d['ends_at'].toString())?.toLocal();
          home=d['show_on_home']!=false; manual=d['show_on_manual_topup']!=false; agency=d['show_on_agency_topup']!=false;
          title.text=(d['title']??title.text).toString(); subtitle.text=(d['subtitle']??subtitle.text).toString();
          if(tiers.isNotEmpty){ min1.text='${tiers[0]['min_coins']}'; pct1.text='${tiers[0]['bonus_percent']}'; }
          if(tiers.length>1){ min2.text='${tiers[1]['min_coins']}'; pct2.text='${tiers[1]['bonus_percent']}'; }
          if(tiers.length>2){ min3.text='${tiers[2]['min_coins']}'; pct3.text='${tiers[2]['bonus_percent']}'; }
          if(tiers.isNotEmpty) svipDays.text='${tiers[0]['duration_days']??5}';
          if(tiers.length>1) vvipDays.text='${tiers[1]['duration_days']??5}';
        });
      }
    } catch(e) { error=e.toString(); }
    if(mounted) setState(()=>loading=false);
  }

  String _dateLabel(DateTime? value) => value == null ? 'No date limit' :
      '${value.day.toString().padLeft(2,'0')}/${value.month.toString().padLeft(2,'0')}/${value.year}';

  Future<void> _pickOfferDate(bool isStart) async {
    final now = DateTime.now();
    final current = isStart ? startsAt : endsAt;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        startsAt = DateTime(picked.year, picked.month, picked.day);
        if (endsAt != null && endsAt!.isBefore(startsAt!)) endsAt = null;
      } else {
        endsAt = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      }
    });
  }

  Widget _slabCard(String name, String detail, List<Widget> fields, IconData icon) =>
    Container(
      margin: const EdgeInsets.only(top: 10, bottom: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xFF28104F), Color(0xFF6633A2), Color(0xFF1AAEB7)],
          begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: const Color(0xFFFFD77A), width: 1.2),
        boxShadow: const [BoxShadow(color: Color(0x3328104F), blurRadius: 12, offset: Offset(0,5))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 42,height: 42,decoration: BoxDecoration(
            shape: BoxShape.circle, color: Colors.white.withOpacity(.16),
            border: Border.all(color: const Color(0xFFFFD77A),width: 1.4)),
            child: Icon(icon,color: const Color(0xFFFFD77A),size: 24)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [
            Text('ZOONL LIVE  •  $name',style: const TextStyle(color: Colors.white,fontWeight: FontWeight.w900,fontSize: 14)),
            Text(detail,style: const TextStyle(color: Color(0xFFFFE4A6),fontSize: 11,fontWeight: FontWeight.w700)),
          ])),
          const Icon(Icons.verified_rounded,color: Color(0xFFFFD77A)),
        ]),
        const SizedBox(height: 12),
        ...fields,
      ]),
    );

  Future<void> _pickBanner() async {
    final file=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:90,maxWidth:2200);
    if(file==null)return;
    setState(()=>saving=true);
    try {
      final bytes=await file.readAsBytes();
      final ext=file.name.contains('.')?file.name.split('.').last.toLowerCase():'jpg';
      final path='${db.auth.currentUser!.id}/topup_offer_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final mime = file.mimeType ?? (ext=='png' ? 'image/png' : ext=='webp' ? 'image/webp' : ext=='gif' ? 'image/gif' : 'image/jpeg');
      await db.storage.from('zoonl-topup-banners').uploadBinary(path,bytes,
        fileOptions:FileOptions(upsert:false,contentType:mime));
      if(mounted) {
        setState(()=>bannerPath=path);
        await _save();
      }
    } catch(e) { if(mounted)setState(()=>error=e.toString()); }
    finally { if(mounted)setState(()=>saving=false); }
  }

  Future<void> _save() async {
    setState(()=>saving=true); error=null;
    try {
      final a=int.parse(min1.text.trim()), b=int.parse(min2.text.trim()), c=int.parse(min3.text.trim());
      final p=double.parse(pct1.text.trim()), q=double.parse(pct2.text.trim()), r=double.parse(pct3.text.trim());
      final sd=int.parse(svipDays.text), vd=int.parse(vvipDays.text);
      if (startsAt != null && endsAt != null && endsAt!.isBefore(startsAt!)) throw ArgumentError('Offer end date must be on or after the start date.');
      await db.rpc('owner_save_zoonl_topup_offer',params:{
        'p_is_enabled':enabled,'p_banner_image_path':bannerPath,'p_title':title.text.trim(),
        'p_subtitle':subtitle.text.trim(),'p_starts_at':startsAt?.toUtc().toIso8601String(),'p_ends_at':endsAt?.toUtc().toIso8601String(),
        'p_show_on_home':home,'p_show_on_manual_topup':manual,'p_show_on_agency_topup':agency,
        'p_tier_1_min_coins':a,'p_tier_1_bonus_percent':p,'p_tier_2_min_coins':b,
        'p_tier_2_bonus_percent':q,'p_tier_3_min_coins':c,'p_tier_3_bonus_percent':r,
        'p_svip_duration_days':sd,'p_vvip_duration_days':vd,
      });
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Top-up offer saved for all users.')));
    } catch(e) { error=e.toString(); }
    if(mounted)setState(()=>saving=false);
  }

  Widget _field(String label,TextEditingController c,{bool number=false}) => Padding(
    padding:const EdgeInsets.only(bottom:10),child:TextField(controller:c,
      keyboardType:number?TextInputType.number:TextInputType.text,
      decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:const Text('Global Top-up Offer')),
    body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
      SwitchListTile(title:const Text('Publish offer to users'),subtitle:const Text('When enabled, the active banner and offer are public in selected app areas.'),value:enabled,onChanged:(v)=>setState(()=>enabled=v)),
      if(bannerPath!=null) ClipRRect(borderRadius:BorderRadius.circular(14),child:Image.network(db.storage.from('zoonl-topup-banners').getPublicUrl(bannerPath!),height:110,fit:BoxFit.cover)),
      OutlinedButton.icon(onPressed:saving?null:_pickBanner,icon:const Icon(Icons.image_outlined),label:const Text('Upload & Publish Banner')),
      _field('Offer title',title),_field('Offer subtitle',subtitle),
      const SizedBox(height:8),
      const Text('GLOBAL OFFER SCHEDULE',style:TextStyle(fontWeight:FontWeight.w900,letterSpacing:1.1)),
      Card(child: Padding(padding:const EdgeInsets.all(12),child:Column(children:[
        Row(children:[const Icon(Icons.event_available_rounded,color:Color(0xFF7A45C5)),const SizedBox(width:8),const Expanded(child:Text('Offer start date')),TextButton(onPressed:saving?null:()=>_pickOfferDate(true),child:Text(_dateLabel(startsAt)))]),
        Row(children:[const Icon(Icons.event_busy_rounded,color:Color(0xFF7A45C5)),const SizedBox(width:8),const Expanded(child:Text('Offer end date')),TextButton(onPressed:saving?null:()=>_pickOfferDate(false),child:Text(_dateLabel(endsAt)))]),
        Align(alignment:Alignment.centerRight,child:TextButton(onPressed:()=>setState(() { startsAt=null; endsAt=null; }),child:const Text('Clear dates'))),
      ]))),
      const SizedBox(height:8),
      _slabCard('BONUS SLAB 01','SVIP reward tier',[
        _field('Minimum coins',min1,number:true),_field('Bonus percentage',pct1,number:true),
      ],Icons.workspace_premium_rounded),
      _slabCard('BONUS SLAB 02','VVIP reward tier',[
        _field('Minimum coins',min2,number:true),_field('Bonus percentage',pct2,number:true),
      ],Icons.diamond_rounded),
      _slabCard('BONUS SLAB 03','Top VVIP bonus tier',[
        _field('Minimum coins',min3,number:true),_field('Bonus percentage',pct3,number:true),
      ],Icons.auto_awesome_rounded),
      _field('SVIP duration days',svipDays,number:true),_field('VVIP duration days',vvipDays,number:true),
      SwitchListTile(title:const Text('Show on Main Page'),value:home,onChanged:(v)=>setState(()=>home=v)),
      SwitchListTile(title:const Text('Show on Manual Top-up'),value:manual,onChanged:(v)=>setState(()=>manual=v)),
      SwitchListTile(title:const Text('Show on Agency Top-up'),value:agency,onChanged:(v)=>setState(()=>agency=v)),
      if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
      FilledButton.icon(onPressed:saving?null:_save,icon:const Icon(Icons.save),label:Text(saving?'Saving…':'Save & Publish Offer')),
    ]),
  );
}
