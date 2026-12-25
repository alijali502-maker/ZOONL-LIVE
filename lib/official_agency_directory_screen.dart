import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class OfficialAgencyDirectoryScreen extends StatefulWidget {
  const OfficialAgencyDirectoryScreen({super.key, required this.agencyType});
  final String agencyType;
  @override
  State<OfficialAgencyDirectoryScreen> createState() => _OfficialAgencyDirectoryScreenState();
}

class _OfficialAgencyDirectoryScreenState extends State<OfficialAgencyDirectoryScreen> {
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> agencies = [];
  bool get host => widget.agencyType == 'host';
  Color get accent => host ? const Color(0xFF8068D8) : const Color(0xFF31AFA8);

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = null; });
    try {
      final raw = await Supabase.instance.client.rpc('get_public_official_agencies',
        params: {'p_agency_type': widget.agencyType});
      final rows = raw is List ? raw.whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
      if (mounted) setState(() { agencies = rows; loading = false; });
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); loading = false; });
    }
  }

  Future<void> contact(Map<String, dynamic> row) async {
    final number = (row['agency_whatsapp'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
    if (number.isEmpty) { message('WhatsApp contact is not available yet.'); return; }
    final ok = await launchUrl(Uri.parse('https://wa.me/$number'), mode: LaunchMode.externalApplication);
    if (!ok) message('WhatsApp could not be opened on this device.');
  }

  void message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFFFF8FD),
    appBar: AppBar(
      title: Text(host ? 'Official Host Agencies' : 'Official Top-up Agencies'),
      backgroundColor: const Color(0xFFF5ECFF),
      foregroundColor: const Color(0xFF4F376B),
    ),
    body: RefreshIndicator(
      onRefresh: load, color: accent,
      child: ListView(padding: const EdgeInsets.all(14), children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: host
              ? const [Color(0xFF57428E), Color(0xFF9278E4), Color(0xFF52BFC2)]
              : const [Color(0xFF167F83), Color(0xFF45BDB1), Color(0xFF8B77D8)]),
            borderRadius: BorderRadius.circular(21),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Icon(Icons.verified_rounded, color: Color(0xFFFFE7A7), size: 24),
              SizedBox(width: 7),
              Text('ZOONL LIVE • OFFICIAL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 8),
            Text(host ? 'OFFICIAL HOST AGENCIES' : 'OFFICIAL TOP-UP AGENCIES',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 5),
            const Text('Owner-approved public profiles and WhatsApp contact only. Private dashboards, earnings, member lists and management controls are not shown.',
              style: TextStyle(color: Colors.white, fontSize: 12, height: 1.35)),
          ]),
        ),
        const SizedBox(height: 14),
        if (loading) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
        else if (error != null) empty('Directory could not load', 'Pull down to retry.')
        else if (agencies.isEmpty) empty('No approved agencies yet', 'Official agencies will appear after the Owner approves and publishes their profile.')
        else ...agencies.map(card),
      ]),
    ),
  );

  Widget card(Map<String, dynamic> row) {
    final avatar = (row['owner_avatar_url'] ?? '').toString();
    final ownerName = (row['owner_display_name'] ?? row['agency_name'] ?? 'Official Agency').toString();
    final agencyName = (row['agency_name'] ?? 'ZOONL LIVE Agency').toString();
    final code = (row['agency_code'] ?? '').toString();
    final zoonlId = (row['owner_zoonl_id'] ?? '').toString();
    final country = (row['country'] ?? '').toString();
    final whatsapp = (row['agency_whatsapp'] ?? '').toString().trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 13), padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withOpacity(.4), width: 1.3),
        boxShadow: const [BoxShadow(color: Color(0x167650B5), blurRadius: 12, offset: Offset(0, 5))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(shape: BoxShape.circle,
              gradient: const LinearGradient(colors: [Color(0xFF8D75D8), Color(0xFFFFD985), Color(0xFF51BEB7)])),
            child: CircleAvatar(radius: 27, backgroundColor: const Color(0xFFF2EAFB),
              backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
              child: avatar.startsWith('http') ? null : Icon(Icons.business_rounded, color: accent))),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ownerName, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF443452), fontWeight: FontWeight.w900, fontSize: 15)),
            Row(children: [
              Expanded(child: Text(agencyName, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 12))),
              Icon(Icons.verified_rounded, color: accent, size: 18),
            ]),
          ])),
        ]),
        const SizedBox(height: 11),
        Container(width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(color: accent.withOpacity(.09), borderRadius: BorderRadius.circular(11)),
          child: const Row(children: [
            Icon(Icons.verified_user_rounded, color: Color(0xFF31AFA8), size: 17),
            SizedBox(width: 6),
            Expanded(child: Text('ZOONL LIVE OFFICIAL AGENCY', style: TextStyle(color: Color(0xFF59456C), fontWeight: FontWeight.w900, fontSize: 10))),
            Icon(Icons.check_circle_rounded, color: Color(0xFF25A878), size: 18),
          ])),
        const SizedBox(height: 10),
        if (code.isNotEmpty) detail(Icons.badge_outlined, 'OFFICIAL AGENCY ID', code),
        if (zoonlId.isNotEmpty) detail(Icons.person_pin_circle_outlined, 'ZOONL ID', zoonlId),
        if (country.isNotEmpty) detail(Icons.public_rounded, 'COUNTRY', country),
        detail(Icons.verified_rounded, 'STATUS', 'OWNER APPROVED'),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: whatsapp.isEmpty ? null : () => contact(row),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1FAF68),
            disabledBackgroundColor: const Color(0xFFE5E5E5), foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 12)),
          icon: const Icon(Icons.chat_rounded),
          label: Text(whatsapp.isEmpty ? 'WHATSAPP CONTACT NOT AVAILABLE' : 'CONTACT OFFICIAL AGENCY ON WHATSAPP'),
        )),
      ]),
    );
  }

  Widget detail(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(children: [
      Icon(icon, color: const Color(0xFF9278A5), size: 16), const SizedBox(width: 7),
      Text('$label  ', style: const TextStyle(color: Color(0xFF887B91), fontSize: 10, fontWeight: FontWeight.w800)),
      Expanded(child: Text(value, style: const TextStyle(color: Color(0xFF4D405B), fontSize: 11, fontWeight: FontWeight.w800))),
    ]),
  );

  Widget empty(String title, String detail) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17)),
    child: Column(children: [
      const Icon(Icons.business_center_outlined, color: Color(0xFF8E76B4), size: 36),
      const SizedBox(height: 9),
      Text(title, style: const TextStyle(color: Color(0xFF4F3D61), fontWeight: FontWeight.w900)),
      const SizedBox(height: 5),
      Text(detail, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF82768B), fontSize: 12)),
    ]),
  );
}
