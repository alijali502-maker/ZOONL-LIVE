import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Data adapter for the exact ZOONL LIVE User Level design.
class UserLevelSpec {
  final int level;
  final String tierName;
  final int coinsRequired;
  final Color c1;
  final Color c2;
  final Color c3;
  final Color rimColor;
  final String badgeUrl;
  final String shapeVariant;

  const UserLevelSpec({
    required this.level,
    required this.tierName,
    required this.coinsRequired,
    required this.c1,
    required this.c2,
    required this.c3,
    required this.rimColor,
    required this.badgeUrl,
    required this.shapeVariant,
  });

  static Color _hex(String? hex) {
    final value = (hex ?? '').trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value)) {
      return const Color(0xFF0369A1);
    }
    return Color(0xFF000000 | int.parse(value, radix: 16));
  }

  factory UserLevelSpec.fromRow(Map<String, dynamic> row) {
    final file = (row['badge_file'] ?? '').toString().trim();
    final badgeUrl = file.isEmpty
        ? ''
        : Supabase.instance.client.storage
            .from('zoonl-live-cosmetics')
            .getPublicUrl(file);
    return UserLevelSpec(
      level: (row['level'] as num?)?.toInt() ?? 1,
      tierName: (row['tier_name'] ?? 'ZOONL User').toString(),
      coinsRequired: (row['coins_required'] as num?)?.toInt() ?? 0,
      c1: _hex(row['c1_hex']?.toString()),
      c2: _hex(row['c2_hex']?.toString()),
      c3: _hex(row['c3_hex']?.toString()),
      rimColor: _hex(row['rim_hex']?.toString()),
      badgeUrl: badgeUrl,
      shapeVariant: (row['shape_variant'] ?? 'blade').toString().toLowerCase(),
    );
  }
}

/// Exact emblem capsule from the supplied ZoonlUserLevelCard design.
/// This compact form is used in Profile and alongside live chat metadata.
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

  @override
  Widget build(BuildContext context) {
    final spec = UserLevelSpec.fromRow(row);
    final emblemSize = compact ? 18.0 : 22.0;
    return Tooltip(
      message: 'Level $level • ${spec.tierName}',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 10,
          vertical: compact ? 3 : 4,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [spec.c2, spec.c3, spec.c1]),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: spec.rimColor, width: compact ? 1.2 : 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spec.badgeUrl.isNotEmpty)
              Image.network(
                spec.badgeUrl,
                width: emblemSize,
                height: emblemSize,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            if (spec.badgeUrl.isNotEmpty) SizedBox(width: compact ? 4 : 6),
            Text(
              'Lv ${spec.level}',
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 10 : 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Exact two-column level card from the supplied integration code.
class ZoonlUserLevelCard extends StatelessWidget {
  final UserLevelSpec spec;
  const ZoonlUserLevelCard({super.key, required this.spec});

  String _formatCoins(int value) {
    if (value == 0) return '0';
    if (value >= 1000000000) {
      return '${(value / 1000000000).toStringAsFixed(value % 1000000000 == 0 ? 0 : 1)}B';
    }
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(value >= 10000000 ? 0 : 1)}M';
    }
    if (value >= 10000) return '${(value / 1000).toStringAsFixed(0)}K';
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final radius = _cardRadiusForLevel(spec.level);
    final isHigh = spec.level >= 51;
    final colors = spec.level == 100
        ? [spec.c1, spec.c2, spec.c3, const Color(0xFF9D174D)]
        : isHigh
            ? [const Color(0xFF0F141B), spec.c3, spec.c1]
            : [spec.c1, spec.c2, spec.c3];

    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipPath(
          clipper: _LevelCardClipper(spec.level, spec.shapeVariant),
          child: Container(
          padding: const EdgeInsets.fromLTRB(10, 26, 10, 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors, stops: spec.level == 100 ? const [0, .34, .68, 1] : null),
            // Level 100 alone receives a polished metallic-glass highlight.
            // Its original Supabase palette and PNG emblem remain untouched.
            foregroundDecoration: spec.level == 100
                ? BoxDecoration(
                    borderRadius: radius,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      stops: [0.0, 0.18, 0.42, 0.72, 1.0],
                      colors: [
                        Color(0x66FFFFFF),
                        Color(0x12FFFFFF),
                        Color(0x00FFFFFF),
                        Color(0x18FFD7F0),
                        Color(0x28FFFFFF),
                      ],
                    ),
                  )
                : null,
            borderRadius: radius,
            border: Border.all(
              color: spec.level == 100
                  ? const Color(0xFFFFE7C2)
                  : spec.rimColor,
              width: spec.level == 100 ? 2.6 : 2,
            ),
            boxShadow: [
              const BoxShadow(color: Color(0x730F141B), offset: Offset(0, 6)),
              const BoxShadow(color: Color(0x730F141B), blurRadius: 16, offset: Offset(0, 10)),
              if (spec.level == 100) ...[
                BoxShadow(
                  color: spec.c2.withOpacity(0.72),
                  blurRadius: 22,
                  spreadRadius: 2,
                  offset: const Offset(0, 0),
                ),
                BoxShadow(
                  color: spec.c3.withOpacity(0.58),
                  blurRadius: 30,
                  spreadRadius: 1,
                  offset: const Offset(0, 5),
                ),
                const BoxShadow(
                  color: Color(0x66FFD6A0),
                  blurRadius: 10,
                  spreadRadius: 1,
                  offset: Offset(0, -2),
                ),
              ],
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(children: [
                Text('Level ${spec.level}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 2),
                Text(spec.tierName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
              ]),
              const SizedBox(height: 8),
              Column(children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [spec.c1, const Color(0xFF0F141B), spec.c2]),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: spec.rimColor),
                  ),
                  child: Text('Chat: Lv ${spec.level}', textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xD90F141B),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: spec.rimColor),
                  ),
                  child: Text('Coins: ${_formatCoins(spec.coinsRequired)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
              ]),
            ],
          ),
          ),
        ),
        Positioned(
          top: -14,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [spec.c2, spec.c3, spec.c1]),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: spec.rimColor, width: 2),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (spec.badgeUrl.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.network(spec.badgeUrl, width: 18, height: 18, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                const SizedBox(width: 6),
                Text('Lv ${spec.level}',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
      ],
    );
  }
}

BorderRadius _cardRadiusForLevel(int level) => BorderRadius.circular(level <= 15 ? 14 : 10);

class _LevelCardClipper extends CustomClipper<Path> {
  final int level;
  final String variant;
  const _LevelCardClipper(this.level, this.variant);
  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    if (level <= 15) return Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(14)));
    final n = level % 5;
    final p = Path();
    switch (variant) {
      case 'shield': p.moveTo(8,0); p.lineTo(w-8,0); p.lineTo(w,10); p.lineTo(w,h*.76); p.lineTo(w*.5,h); p.lineTo(0,h*.76); p.lineTo(0,10); p.close(); break;
      case 'halberd': p.moveTo(0,0); p.lineTo(w*.82,0); p.lineTo(w,h*.12); p.lineTo(w*.90,h*.5); p.lineTo(w,h*.88); p.lineTo(w*.82,h); p.lineTo(0,h); p.lineTo(w*.08,h*.5); p.close(); break;
      case 'wings': p.moveTo(0,0); p.lineTo(w*.22,h*.08); p.lineTo(w*.5,0); p.lineTo(w*.78,h*.08); p.lineTo(w,0); p.lineTo(w*.94,h*.5); p.lineTo(w,h); p.lineTo(w*.5,h*.90); p.lineTo(0,h); p.lineTo(w*.06,h*.5); p.close(); break;
      case 'scepter': p.moveTo(w*.12,0); p.lineTo(w*.88,0); p.lineTo(w,h*.16); p.lineTo(w*.88,h); p.lineTo(w*.12,h); p.lineTo(0,h*.84); p.close(); break;
      case 'eagle': p.moveTo(0,h*.12); p.lineTo(w*.5,0); p.lineTo(w,h*.12); p.lineTo(w*.92,h*.82); p.lineTo(w*.5,h); p.lineTo(w*.08,h*.82); p.close(); break;
      case 'dragon': final cut = n.isEven ? 13.0 : 8.0; p.moveTo(cut,0); p.lineTo(w-cut,0); p.lineTo(w,cut); p.lineTo(w,h-cut); p.lineTo(w-cut,h); p.lineTo(cut,h); p.lineTo(0,h-cut); p.lineTo(0,cut); p.close(); break;
      case 'phoenix': p.moveTo(0,h*.12); p.lineTo(w*.22,h*.18); p.lineTo(w*.36,0); p.lineTo(w*.5,h*.12); p.lineTo(w*.64,0); p.lineTo(w*.78,h*.18); p.lineTo(w,h*.12); p.lineTo(w*.92,h*.88); p.lineTo(w*.5,h); p.lineTo(w*.08,h*.88); p.close(); break;
      default: final inset = 6.0 + n*1.5; p.moveTo(0,0); p.lineTo(w-inset,0); p.lineTo(w,h*.16); p.lineTo(w-inset,h*.32); p.lineTo(w,h*.5); p.lineTo(w-inset,h*.68); p.lineTo(w,h*.84); p.lineTo(w-inset,h); p.lineTo(0,h); p.lineTo(inset,h*.5); p.close();
    }
    return p;
  }
  @override bool shouldReclip(covariant _LevelCardClipper old) => old.level != level || old.variant != variant;
}

/// Exact Live Broadcast Room Chat Bubble from the supplied integration code.
class LiveRoomChatBubble extends StatelessWidget {
  final UserLevelSpec spec;
  final String username;
  final String message;

  const LiveRoomChatBubble({
    super.key,
    required this.spec,
    required this.username,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          const Color(0xFF0F141B),
          spec.c3.withOpacity(0.45),
          const Color(0xFF0F141B),
        ]),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: spec.rimColor),
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [const Color(0xFF0F141B), spec.c1, spec.c2]),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: spec.rimColor),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (spec.badgeUrl.isNotEmpty)
              Image.network(spec.badgeUrl, width: 14, height: 14, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            const SizedBox(width: 4),
            Text('Lv ${spec.level}',
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text('$username: $message',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13)),
        ),
      ]),
    );
  }
}
