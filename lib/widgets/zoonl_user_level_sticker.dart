import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Shared User Level emblem + horizontal ribbon used by Profile, Level screen
/// and Live chat. The circular artwork is only the emblem; the level identity
/// is carried by the coloured ribbon beside it.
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

  Color _hex(String? raw, Color fallback) {
    final value = (raw ?? '').trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value)) return fallback;
    return Color(0xFF000000 | int.parse(value, radix: 16));
  }

  List<Color> _gradientColors(String? raw, List<Color> fallback) {
    final matches = RegExp(r'#[0-9a-fA-F]{6}').allMatches(raw ?? '');
    final colors = matches.map((m) => _hex(m.group(0), fallback.first)).toList();
    if (colors.length >= 2) return colors;
    return fallback;
  }

  Color _shadowColor(String? raw, Color fallback) {
    final matches = RegExp(r'#[0-9a-fA-F]{6}').allMatches(raw ?? '').toList();
    return matches.isEmpty ? fallback : _hex(matches.last.group(0), fallback);
  }

  @override
  Widget build(BuildContext context) {
    final c1 = _hex(row['c1_hex']?.toString(), const Color(0xFF0756C9));
    final c2 = _hex(row['c2_hex']?.toString(), const Color(0xFF0D8FCB));
    final c3 = _hex(row['c3_hex']?.toString(), const Color(0xFF34D7D0));
    final rim = _hex(row['chat_ribbon_border']?.toString(),
        _hex(row['rim_hex']?.toString(), const Color(0xFFFBBF24)));
    final ribbonColors = _gradientColors(
      row['chat_ribbon_bg']?.toString(),
      [c1, c2, c3],
    );
    final glow = _shadowColor(
      row['chat_ribbon_shadow']?.toString(),
      _hex(row['glow_accent']?.toString(), c2),
    );
    final title = (row['frame_name'] ?? row['tier_name'] ?? 'User Level').toString();
    final svg = (row['badge_svg'] ?? '').toString().trim();
    final file = (row['badge_file'] ?? '').toString().trim();
    final imageUrl = file.isEmpty
        ? ''
        : Supabase.instance.client.storage.from('zoonl-live-cosmetics').getPublicUrl(file);

    final badgeSize = compact ? 29.0 : 42.0;
    final emblemSize = compact ? 17.0 : 25.0;
    final ribbonHeight = compact ? 23.0 : 31.0;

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
                BoxShadow(color: glow.withOpacity(.6), blurRadius: compact ? 6 : 12),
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
            SizedBox(width: compact ? 2 : 4),
            Flexible(
              child: Container(
                constraints: BoxConstraints(minHeight: ribbonHeight),
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 5 : 8,
                  vertical: compact ? 2 : 4,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: ribbonColors,
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(compact ? 3 : 5),
                    topRight: Radius.circular(compact ? 9 : 13),
                    bottomRight: Radius.circular(compact ? 9 : 13),
                    bottomLeft: Radius.circular(compact ? 3 : 5),
                  ),
                  border: Border.all(color: rim, width: compact ? .8 : 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: glow.withOpacity(.48),
                      blurRadius: compact ? 5 : 10,
                      spreadRadius: compact ? 0 : .5,
                    ),
                    BoxShadow(
                      color: Colors.black.withOpacity(.28),
                      blurRadius: 3,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'LV $level',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: compact ? 7.5 : 10,
                        height: 1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: compact ? .15 : .35,
                        shadows: const [Shadow(color: Colors.black87, blurRadius: 3)],
                      ),
                    ),
                    SizedBox(height: compact ? 1 : 2),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withOpacity(.98),
                        fontSize: compact ? 5.8 : 7.5,
                        height: 1,
                        fontWeight: FontWeight.w800,
                        shadows: const [Shadow(color: Colors.black87, blurRadius: 2)],
                      ),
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
