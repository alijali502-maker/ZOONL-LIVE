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
      await db.rpc('owner_save_zoonl_topup_offer',params:{
        'p_is_enabled':enabled,'p_banner_image_path':bannerPath,'p_title':title.text.trim(),
        'p_subtitle':subtitle.text.trim(),'p_starts_at':null,'p_ends_at':null,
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
      const Text('BONUS SLABS',style:TextStyle(fontWeight:FontWeight.w900)),
      _field('Tier 1 minimum coins',min1,number:true),_field('Tier 1 bonus %',pct1,number:true),
      _field('Tier 2 minimum coins',min2,number:true),_field('Tier 2 bonus %',pct2,number:true),
      _field('Tier 3 minimum coins',min3,number:true),_field('Tier 3 bonus %',pct3,number:true),
      _field('SVIP duration days',svipDays,number:true),_field('VVIP duration days',vvipDays,number:true),
      SwitchListTile(title:const Text('Show on Main Page'),value:home,onChanged:(v)=>setState(()=>home=v)),
      SwitchListTile(title:const Text('Show on Manual Top-up'),value:manual,onChanged:(v)=>setState(()=>manual=v)),
      SwitchListTile(title:const Text('Show on Agency Top-up'),value:agency,onChanged:(v)=>setState(()=>agency=v)),
      if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
      FilledButton.icon(onPressed:saving?null:_save,icon:const Icon(Icons.save),label:Text(saving?'Saving…':'Save & Publish Offer')),
    ]),
  );
}
