import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ZoonlTopupOfferBanner extends StatelessWidget {
  final VoidCallback onTap;
  final bool home;
  final bool agency;
  const ZoonlTopupOfferBanner({super.key, required this.onTap, this.home = false, this.agency = false});

  Future<Map<String, dynamic>?> _load() async {
    final raw = await Supabase.instance.client.rpc('get_public_zoonl_topup_offer');
    if (raw is! Map) return null;
    return Map<String, dynamic>.from(raw);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>?>(
    future: _load(),
    builder: (context, snapshot) {
      final data = snapshot.data;
      if (!snapshot.hasData || data == null || data['active'] != true ||
          (home ? data['show_on_home'] != true : agency ? data['show_on_agency_topup'] != true : data['show_on_manual_topup'] != true)) {
        return const SizedBox.shrink();
      }
      final path = (data['banner_image_path'] ?? '').toString();
      final imageUrl = path.isEmpty ? '' :
        Supabase.instance.client.storage.from('zoonl-topup-banners').getPublicUrl(path);
      final tiers = (data['tiers'] is List ? data['tiers'] as List : const [])
          .whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
      final offers = tiers.map((e) => '${_short((e['min_coins'] as num?)?.toInt() ?? 0)} +${e['bonus_percent']}%')
          .join('   •   ');
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: const Color(0xFF24113F),
          borderRadius: BorderRadius.circular(15),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: home ? 82 : 104,
              width: double.infinity,
              child: Stack(fit: StackFit.expand, children: [
                if (imageUrl.isNotEmpty)
                  Image.network(imageUrl, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const DecoratedBox(
                      decoration: BoxDecoration(color: Color(0xFF27104D)),
                      child: Center(child: Text('ZOONL LIVE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
                    ))
                else ...[
                  const DecoratedBox(decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [Color(0xFF27104D), Color(0xFF5A2391), Color(0xFFB45C9C)]))),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: Row(children: [
                      const Icon(Icons.diamond_rounded, color: Color(0xFFFFD77A), size: 28),
                      const SizedBox(width: 10),
                      Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text((data['title'] ?? 'ZOONL LIVE TOP-UP OFFER').toString(),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white,fontSize: 13,fontWeight: FontWeight.w900)),
                          const SizedBox(height: 4),
                          Text(offers.isEmpty ? 'Special bonus on eligible top-ups' : offers,
                            maxLines: 1,overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFFFE4A6),fontSize: 11,fontWeight: FontWeight.w800)),
                        ])),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward_ios_rounded,color: Colors.white,size: 15),
                    ]),
                  ),
                ],
              ]),
            ),
          ),
        ),
      );
    },
  );

  static String _short(int value) {
    if (value >= 10000000) return '${(value / 10000000).toStringAsFixed(value % 10000000 == 0 ? 0 : 1)}Cr';
    if (value >= 100000) return '${(value / 100000).toStringAsFixed(value % 100000 == 0 ? 0 : 1)}L';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 1)}K';
    return value.toString();
  }
}
