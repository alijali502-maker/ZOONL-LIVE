import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One User Level badge renderer shared by Profile, Level screen and Live chat.
/// The vector badge is sourced from user_levels.badge_svg; the 3D range emblem
/// remains a separate Supabase storage layer above the vector badge.
class ZoonlUserLevelSticker extends StatelessWidget {
  const ZoonlUserLevelSticker({
    super.key,
    required this.level,
    required this.row,
    this.compact = false,
  });

  final int level;
  final Map<String, dynamic> row;
  final bool compact;

  Color _hex(String key, String fallback) {
    final raw = (row[key] ?? fallback).toString().replaceFirst('#', '');
    final value = int.tryParse(raw, radix: 16);
    return Color(0xFF000000 | (value ?? int.parse(fallback.replaceFirst('#', ''), radix: 16)));
  }

  @override
  Widget build(BuildContext context) {
    final c1 = _hex('c1_hex', '#0756C9');
    final c2 = _hex('c2_hex', '#0D8FCB');
    final c3 = _hex('c3_hex', '#34D7D0');
    final rim = _hex('badge_border', row['rim_hex']?.toString() ?? '#FBBF24');
    final glow = _hex('glow_core', row['glow_accent']?.toString() ?? '#0D8FCB');
    final title = (row['frame_name'] ?? row['tier_name'] ?? 'User Level').toString();
    final svg = (row['badge_svg'] ?? '').toString().trim();
    final file = (row['badge_file'] ?? '').toString().trim();
    final imageUrl = file.isEmpty
        ? ''
        : Supabase.instance.client.storage.from('zoonl-live-cosmetics').getPublicUrl(file);
    final badgeSize = compact ? 29.0 : 42.0;
    final emblemSize = compact ? 15.0 : 22.0;

    final Widget badgeArtwork = svg.startsWith('<svg')
        ? SvgPicture.string(svg, fit: BoxFit.contain)
        : Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [c1, c2, c3],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: rim, width: compact ? 1.2 : 1.8),
              boxShadow: [
                BoxShadow(color: glow.withOpacity(.55), blurRadius: compact ? 6 : 12),
                BoxShadow(color: rim.withOpacity(.35), blurRadius: compact ? 2 : 5),
              ],
            ),
            child: Center(
              child: Text('$level', style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 9 : 12,
                fontWeight: FontWeight.w900,
                shadows: const [Shadow(color: Colors.black87, blurRadius: 3)],
              )),
            ),
          );

    return Tooltip(
      message: 'USER LEVEL $level • $title',
      child: SizedBox(
        height: badgeSize,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: badgeSize,
              height: badgeSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(child: badgeArtwork),
                  if (imageUrl.isNotEmpty)
                    Image.network(
                      imageUrl,
                      width: emblemSize,
                      height: emblemSize,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
            SizedBox(width: compact ? 3 : 6),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('LV $level', maxLines: 1,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 8 : 10,
                    height: 1,
                    fontWeight: FontWeight.w900,
                    shadows: const [Shadow(color: Colors.black87, blurRadius: 3)],
                  )),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withOpacity(.96),
                    fontSize: compact ? 5.8 : 7.2,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    shadows: const [Shadow(color: Colors.black87, blurRadius: 2)],
                  )),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
