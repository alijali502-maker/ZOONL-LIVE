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
    // Profile can still supply the correct level when the optional Supabase
    // level-row lookup is empty or temporarily unavailable. Preserve every
    // field from a real row, and only fall back for the missing level number.
    final rowLevel = (row['level'] as num?)?.toInt();
    final resolvedRow = <String, dynamic>{
      ...row,
      'level': rowLevel ?? level,
    };
    final spec = UserLevelSpec.fromRow(resolvedRow);
    final emblemSize = compact ? 18.0 : 22.0;
    final isFinalLevel = spec.level == 100;
    // Level 100 uses three clearly separated jewel colors, including true red.
    final badgeColors = isFinalLevel
        ? const [
            Color(0xFF2563EB),
            Color(0xFF9333EA),
            Color(0xFFEF4444),
          ]
        : [spec.c2, spec.c3, spec.c1];
    // The design page and compact profile badge now share Supabase's
    // shape_variant as the source of truth. Keep the existing level grouping
    // as a safe fallback for older or incomplete rows.
    final smallShape = _smallBadgeShapeForSpec(spec.level, spec.shapeVariant);
    final badge = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 10,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: badgeColors,
          stops: isFinalLevel ? const [0.0, 0.50, 1.0] : null,
        ),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: isFinalLevel ? const Color(0xFFFFD0D0) : spec.rimColor,
          width: isFinalLevel ? 2.2 : (compact ? 1.2 : 2),
        ),
        boxShadow: [
          BoxShadow(
            color: isFinalLevel
                ? const Color(0xCC2563EB)
                : spec.rimColor.withOpacity(0.35),
            blurRadius: isFinalLevel ? 15 : 5,
            spreadRadius: isFinalLevel ? 1.4 : 0,
          ),
          if (isFinalLevel)
            const BoxShadow(
              color: Color(0xB86D28D9),
              blurRadius: 20,
              spreadRadius: 1,
            ),
          if (isFinalLevel)
            const BoxShadow(
              color: Color(0x99BE185D),
              blurRadius: 17,
              spreadRadius: 1,
              offset: Offset(2, 1),
            ),
        ],
      ),
      child: Stack(
        children: [
          Row(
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
                  shadows: isFinalLevel
                      ? const [
                          Shadow(color: Color(0xCCFFFFFF), blurRadius: 5),
                          Shadow(color: Color(0xFFEF4444), blurRadius: 9),
                        ]
                      : null,
                ),
              ),
            ],
          ),
          if (isFinalLevel)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      stops: [0.0, 0.22, 0.58, 1.0],
                      colors: [
                        Color(0x66FFFFFF),
                        Color(0x12FFFFFF),
                        Color(0x00FFFFFF),
                        Color(0x66FF7777),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    final shapedBadge = spec.level <= 15
        ? badge
        : ClipPath(
            clipper: _SmallLevelBadgeClipper(spec.level, smallShape),
            child: badge,
          );
    return Tooltip(
      message: 'Level $level • ${spec.tierName}',
      child: spec.level <= 15
          ? shapedBadge
          : Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                boxShadow: [
                  BoxShadow(
                    color: isFinalLevel
                        ? const Color(0xCC2563EB)
                        : spec.rimColor.withOpacity(0.28),
                    blurRadius: isFinalLevel ? 19 : 5,
                    spreadRadius: isFinalLevel ? 2 : 0,
                  ),
                  if (isFinalLevel)
                    const BoxShadow(
                      color: Color(0x99BE185D),
                      blurRadius: 22,
                      spreadRadius: 1,
                      offset: Offset(3, 0),
                    ),
                ],
              ),
              child: shapedBadge,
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
        ? [const Color(0xFF0F141B), const Color(0xFF7C3AED), const Color(0xFF1D4ED8)]
        : isHigh
            ? [const Color(0xFF0F141B), spec.c3, spec.c1]
            : [spec.c1, spec.c2, spec.c3];

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 26, 10, 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors),
            borderRadius: radius,
            border: Border.all(color: spec.rimColor, width: 2),
            boxShadow: const [
              BoxShadow(color: Color(0x730F141B), offset: Offset(0, 6)),
              BoxShadow(color: Color(0x730F141B), blurRadius: 16, offset: Offset(0, 10)),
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
        Positioned(
          top: -14,
          left: 0,
          right: 0,
          child: Center(
            // Reuse the exact compact badge used by Profile and live chat.
            // The existing 3D emblem remains 18x18 and keeps its original fit.
            child: _liveChatLevelBadge(
              spec,
              iconSize: 18,
              iconFit: BoxFit.cover,
              compact: true,
            ),
          ),
        ),
      ],
    );
  }
}

BorderRadius _cardRadiusForLevel(int level) {
  if (level <= 15) return BorderRadius.circular(14);
  if (level <= 25 || level == 100) {
    return const BorderRadius.only(
      topLeft: Radius.circular(20),
      bottomRight: Radius.circular(20),
      topRight: Radius.circular(4),
      bottomLeft: Radius.circular(4),
    );
  }
  switch (((level - 26) ~/ 2) % 5) {
    case 0:
      return const BorderRadius.only(topLeft: Radius.circular(20), bottomRight: Radius.circular(20));
    case 1:
      return const BorderRadius.only(topRight: Radius.circular(20), bottomLeft: Radius.circular(20));
    case 2:
      return const BorderRadius.vertical(top: Radius.circular(20), bottom: Radius.circular(4));
    case 3:
      return const BorderRadius.only(
        topLeft: Radius.circular(4), topRight: Radius.circular(20),
        bottomLeft: Radius.circular(20), bottomRight: Radius.circular(4),
      );
    default:
      return const BorderRadius.vertical(top: Radius.circular(4), bottom: Radius.circular(20));
  }
}


/// Resolve the compact silhouette from the same Supabase design row used by
/// UserLevelDesignScreen. The level-based mapping remains a fallback only.
String _smallBadgeShapeForSpec(int level, String rawVariant) {
  final variant = rawVariant.trim().toLowerCase().replaceAll('-', '_').replaceAll(' ', '_');
  if (variant.isEmpty || variant == 'original') return _smallBadgeShapeForLevel(level);
  if (variant.contains('phoenix')) return 'phoenix';
  if (variant.contains('dragon_crest') || variant.contains('dragoncrest')) return 'dragon_crest';
  if (variant.contains('dragon')) return 'dragon';
  if (variant.contains('imperial_eagle') || variant.contains('imperialeagle')) return 'imperial_eagle';
  if (variant.contains('eagle')) return 'eagle';
  if (variant.contains('royal_scepter') || variant.contains('royalscepter')) return 'royal_scepter';
  if (variant.contains('scepter') || variant.contains('specter')) return 'scepter';
  if (variant.contains('seraph')) return 'seraph';
  if (variant.contains('wing_shield') || variant.contains('wingshield')) return 'wing_shield';
  if (variant.contains('wing')) return 'wings';
  if (variant.contains('ruby_halberd') || variant.contains('rubyhalberd')) return 'ruby_halberd';
  if (variant.contains('halberd')) return 'halberd';
  if (variant.contains('emerald') || variant.contains('crest')) return 'emerald_crest';
  if (variant.contains('aegis')) return 'aegis';
  if (variant.contains('shield')) return 'shield';
  if (variant.contains('blade') || variant.contains('sword')) return 'royal_blades';
  return _smallBadgeShapeForLevel(level);
}

/// Compact profile badge progression. Level-history cards do not use this mapping.
String _smallBadgeShapeForLevel(int level) {
  if (level <= 15) return 'original';
  if (level <= 20) return 'royal_blades';
  if (level <= 25) return 'shield';
  if (level <= 30) return 'aegis';
  if (level <= 35) return 'emerald_crest';
  if (level <= 40) return 'wing_shield';
  if (level <= 45) return 'halberd';
  if (level <= 50) return 'ruby_halberd';
  if (level <= 55) return 'wings';
  if (level <= 60) return 'seraph';
  if (level <= 65) return 'scepter';
  if (level <= 70) return 'royal_scepter';
  if (level <= 75) return 'eagle';
  if (level <= 80) return 'imperial_eagle';
  if (level <= 85) return 'dragon';
  if (level <= 90) return 'dragon_crest';
  return 'phoenix';
}

/// Shape treatment belongs only to the compact/profile level badge.
/// Level-history cards deliberately retain their original layout.
class _SmallLevelBadgeClipper extends CustomClipper<Path> {
  final int level;
  final String variant;
  const _SmallLevelBadgeClipper(this.level, this.variant);

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final p = Path();
    switch (variant) {
      case 'royal_blades':
        p.moveTo(0, h * .18); p.lineTo(w * .18, 0); p.lineTo(w * .42, h * .22);
        p.lineTo(w * .5, 0); p.lineTo(w * .58, h * .22); p.lineTo(w * .82, 0);
        p.lineTo(w, h * .18); p.lineTo(w * .88, h); p.lineTo(w * .12, h); p.close();
        break;
      case 'aegis':
        p.moveTo(w * .5, 0); p.lineTo(w, h * .2); p.lineTo(w * .88, h * .76);
        p.lineTo(w * .5, h); p.lineTo(w * .12, h * .76); p.lineTo(0, h * .2); p.close();
        break;
      case 'emerald_crest':
        p.moveTo(0, h * .12); p.lineTo(w * .28, h * .12); p.lineTo(w * .5, 0);
        p.lineTo(w * .72, h * .12); p.lineTo(w, h * .12); p.lineTo(w * .9, h * .88);
        p.lineTo(w * .5, h); p.lineTo(w * .1, h * .88); p.close();
        break;
      case 'wing_shield':
        p.moveTo(0, 0); p.lineTo(w * .28, h * .18); p.lineTo(w * .5, 0);
        p.lineTo(w * .72, h * .18); p.lineTo(w, 0); p.lineTo(w * .86, h * .72);
        p.lineTo(w * .5, h); p.lineTo(w * .14, h * .72); p.close();
        break;
      case 'ruby_halberd':
        p.moveTo(0, h * .22); p.lineTo(w * .22, 0); p.lineTo(w * .78, 0);
        p.lineTo(w, h * .22); p.lineTo(w * .82, h * .5); p.lineTo(w, h * .78);
        p.lineTo(w * .78, h); p.lineTo(w * .22, h); p.lineTo(0, h * .78);
        p.lineTo(w * .18, h * .5); p.close();
        break;
      case 'seraph':
        p.moveTo(0, h * .12); p.lineTo(w * .25, h * .28); p.lineTo(w * .5, 0);
        p.lineTo(w * .75, h * .28); p.lineTo(w, h * .12); p.lineTo(w * .88, h * .82);
        p.lineTo(w * .5, h); p.lineTo(w * .12, h * .82); p.close();
        break;
      case 'royal_scepter':
        p.moveTo(w * .5, 0); p.lineTo(w, h * .28); p.lineTo(w * .82, h);
        p.lineTo(w * .18, h); p.lineTo(0, h * .28); p.close();
        break;
      case 'imperial_eagle':
        p.moveTo(0, h * .08); p.lineTo(w * .32, h * .22); p.lineTo(w * .5, 0);
        p.lineTo(w * .68, h * .22); p.lineTo(w, h * .08); p.lineTo(w * .88, h * .78);
        p.lineTo(w * .5, h); p.lineTo(w * .12, h * .78); p.close();
        break;
      case 'dragon_crest':
        p.moveTo(0, h * .2); p.lineTo(w * .2, 0); p.lineTo(w * .38, h * .18);
        p.lineTo(w * .5, 0); p.lineTo(w * .62, h * .18); p.lineTo(w * .8, 0);
        p.lineTo(w, h * .2); p.lineTo(w * .86, h * .8); p.lineTo(w * .5, h);
        p.lineTo(w * .14, h * .8); p.close();
        break;
      case 'shield':
        p.moveTo(5, 0); p.lineTo(w - 5, 0); p.lineTo(w, 5);
        p.lineTo(w, h * .72); p.lineTo(w * .5, h);
        p.lineTo(0, h * .72); p.lineTo(0, 5); p.close();
        break;
      case 'halberd':
        p.moveTo(0, 0); p.lineTo(w * .86, 0); p.lineTo(w, h * .22);
        p.lineTo(w * .92, h * .5); p.lineTo(w, h * .78);
        p.lineTo(w * .86, h); p.lineTo(0, h); p.lineTo(w * .08, h * .5);
        p.close();
        break;
      case 'wings':
        p.moveTo(0, 0); p.lineTo(w * .22, h * .12); p.lineTo(w * .5, 0);
        p.lineTo(w * .78, h * .12); p.lineTo(w, 0); p.lineTo(w * .94, h * .5);
        p.lineTo(w, h); p.lineTo(w * .5, h * .88); p.lineTo(0, h);
        p.lineTo(w * .06, h * .5); p.close();
        break;
      case 'scepter':
        p.moveTo(w * .1, 0); p.lineTo(w * .9, 0); p.lineTo(w, h * .2);
        p.lineTo(w * .9, h); p.lineTo(w * .1, h); p.lineTo(0, h * .8);
        p.close();
        break;
      case 'eagle':
        p.moveTo(0, h * .18); p.lineTo(w * .5, 0); p.lineTo(w, h * .18);
        p.lineTo(w * .92, h * .82); p.lineTo(w * .5, h);
        p.lineTo(w * .08, h * .82); p.close();
        break;
      case 'dragon':
        final n = level.isEven ? 4.0 : 7.0;
        p.moveTo(n, 0); p.lineTo(w - n, 0); p.lineTo(w, n);
        p.lineTo(w, h - n); p.lineTo(w - n, h); p.lineTo(n, h);
        p.lineTo(0, h - n); p.lineTo(0, n); p.close();
        break;
      case 'phoenix':
        p.moveTo(0, h * .2); p.lineTo(w * .22, h * .28);
        p.lineTo(w * .36, 0); p.lineTo(w * .5, h * .16);
        p.lineTo(w * .64, 0); p.lineTo(w * .78, h * .28);
        p.lineTo(w, h * .2); p.lineTo(w * .92, h * .82);
        p.lineTo(w * .5, h); p.lineTo(w * .08, h * .82); p.close();
        break;
      default:
        final cut = 4.0 + (level % 4);
        p.moveTo(0, 0); p.lineTo(w - cut, 0); p.lineTo(w, h * .25);
        p.lineTo(w - cut, h * .5); p.lineTo(w, h * .75);
        p.lineTo(w - cut, h); p.lineTo(0, h); p.lineTo(cut, h * .5);
        p.close();
    }
    return p;
  }

  @override
  bool shouldReclip(covariant _SmallLevelBadgeClipper old) =>
      old.level != level || old.variant != variant;
}

/// Uses the same five-level compact silhouette in chat previews and live chat.
Widget _liveChatLevelBadge(
  UserLevelSpec spec, {
  double iconSize = 14,
  BoxFit iconFit = BoxFit.contain,
  bool compact = false,
}) {
  final isFinalLevel = spec.level == 100;
  // Keep each five-level family's existing color identity. The level index
  // only varies edge intensity subtly, so adjacent levels do not look cloned.
  final edgeStep = spec.level % 5;
  final glowBlur = isFinalLevel ? 16.0 : 4.5 + edgeStep * 0.65;
  final glowAlpha = isFinalLevel ? 0.78 : 0.20 + edgeStep * 0.025;
  final colors = isFinalLevel
      ? const [Color(0xFF2563EB), Color(0xFF9333EA), Color(0xFFEF4444)]
      : [spec.c2, spec.c3, spec.c1];
  final badge = Container(
    padding: EdgeInsets.symmetric(
      horizontal: compact ? 10 : 8,
      vertical: compact ? 3 : 3,
    ),
    decoration: BoxDecoration(
      gradient: LinearGradient(colors: colors),
      borderRadius: BorderRadius.circular(7),
      border: Border.all(
        color: isFinalLevel ? const Color(0xFFFFD0D0) : spec.rimColor,
        width: isFinalLevel ? 2.0 : 1.2 + (edgeStep == 0 ? 0.0 : 0.15),
      ),
      boxShadow: [
        BoxShadow(
          color: isFinalLevel
              ? const Color(0xCC7C3AED)
              : spec.rimColor.withOpacity(glowAlpha),
          blurRadius: glowBlur,
          spreadRadius: isFinalLevel ? 1.2 : edgeStep * 0.12,
        ),
        if (isFinalLevel)
          const BoxShadow(
            color: Color(0xA6EF4444),
            blurRadius: 20,
            spreadRadius: 1,
          ),
      ],
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      if (spec.badgeUrl.isNotEmpty)
        Image.network(
          spec.badgeUrl,
          width: iconSize,
          height: iconSize,
          fit: iconFit,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      const SizedBox(width: 4),
      Text(
        'Lv ${spec.level}',
        style: TextStyle(
          color: Colors.white,
          fontSize: compact ? 12 : 11,
          fontWeight: FontWeight.w700,
          shadows: isFinalLevel
              ? const [Shadow(color: Color(0xDDFFFFFF), blurRadius: 6)]
              : null,
        ),
      ),
    ]),
  );
  if (spec.level <= 15) return badge;
  final shaped = ClipPath(
    clipper: _SmallLevelBadgeClipper(
      spec.level,
      _smallBadgeShapeForSpec(spec.level, spec.shapeVariant),
    ),
    child: badge,
  );
  // Keep the rim light outside the clip so the edge remains visible without
  // moving, scaling, or repainting the 3D PNG inside the badge.
  return Container(
    decoration: BoxDecoration(
      boxShadow: [
        BoxShadow(
          color: isFinalLevel
              ? const Color(0xCC7C3AED)
              : spec.rimColor.withOpacity(glowAlpha),
          blurRadius: isFinalLevel ? 18 : glowBlur,
          spreadRadius: isFinalLevel ? 1.4 : edgeStep * 0.10,
        ),
      ],
    ),
    child: shaped,
  );
}

/// Exact Live Broadcast Room Chat Bubble from the supplied integration code.
class LiveRoomChatBubble extends StatelessWidget {
  final UserLevelSpec spec;
  final String username;
  final String message;
  final bool isSvip;

  const LiveRoomChatBubble({
    super.key,
    required this.spec,
    required this.username,
    required this.message,
    this.isSvip = false,
  });

  @override
  Widget build(BuildContext context) {
    final nameColor = isSvip ? const Color(0xFFFF1744) : Colors.white;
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
        _liveChatLevelBadge(spec),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(children: [
              TextSpan(text: '$username: ', style: TextStyle(
                color: nameColor, fontSize: 13, fontWeight: isSvip ? FontWeight.w900 : FontWeight.w600,
                shadows: isSvip ? const [Shadow(color: Color(0xFFFF1744), blurRadius: 10)] : null,
              )),
              TextSpan(text: message, style: const TextStyle(color: Colors.white, fontSize: 13)),
            ]),
          ),
        ),
      ]),
    );
  }
}
