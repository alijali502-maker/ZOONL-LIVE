import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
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
  final String badgeSvg;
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
    required this.badgeSvg,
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
      badgeSvg: (row['badge_svg'] ?? '').toString(),
      shapeVariant: (row['shape_variant'] ?? 'blade').toString(),
      level: (row['level'] as num?)?.toInt() ?? 1,
      tierName: (row['tier_name'] ?? 'ZOONL User').toString(),
      coinsRequired: (row['coins_required'] as num?)?.toInt() ?? 0,
      c1: _hex(row['c1_hex']?.toString()),
      c2: _hex(row['c2_hex']?.toString()),
      c3: _hex(row['c3_hex']?.toString()),
      rimColor: _hex(row['rim_hex']?.toString()),
      badgeUrl: badgeUrl,
    );
  }

  bool get hasBadge => badgeSvg.trim().isNotEmpty || badgeUrl.isNotEmpty;

  Widget buildBadge({required double width, required double height}) {
    if (badgeSvg.trim().isNotEmpty) {
      return SvgPicture.string(
        badgeSvg,
        width: width,
        height: height,
        fit: BoxFit.contain,
        placeholderBuilder: (_) => const SizedBox.shrink(),
      );
    }
    if (badgeUrl.isNotEmpty) {
      return Image.network(
        badgeUrl,
        width: width,
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }
    return const SizedBox.shrink();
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
    final emblemWidth = compact ? 21.0 : 25.0;
    final emblemHeight = compact ? 23.0 : 28.0;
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
            if (spec.hasBadge)
              spec.buildBadge(width: emblemWidth, height: emblemHeight),
            if (spec.hasBadge) SizedBox(width: compact ? 4 : 6),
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
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [spec.c2, spec.c3, spec.c1]),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: spec.rimColor, width: 2),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (spec.hasBadge)
                  spec.buildBadge(width: 22, height: 25),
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
            if (spec.hasBadge)
              spec.buildBadge(width: 17, height: 19),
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
