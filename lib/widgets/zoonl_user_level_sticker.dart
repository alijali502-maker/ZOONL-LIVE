import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

  Color _color(String key, String fallback) {
    final raw = (row[key] ?? fallback).toString().replaceFirst('#', '');
    final value = int.tryParse(raw, radix: 16);
    return Color(0xFF000000 | (value ?? int.parse(fallback.replaceFirst('#', ''), radix: 16)));
  }

  @override
  Widget build(BuildContext context) {
    final c1 = _color('c1_hex', '#0369A1');
    final c2 = _color('c2_hex', '#0F766E');
    final c3 = _color('c3_hex', '#BAE6FD');
    final rim = _color('rim_hex', '#075985');
    final title = (row['tier_name'] ?? 'User Level').toString();
    final file = (row['badge_file'] ?? '').toString();
    final imageUrl = file.isEmpty
        ? ''
        : Supabase.instance.client.storage.from('level-badges').getPublicUrl('user/$file');
    final emblemSize = compact ? 19.0 : 25.0;
    return Tooltip(
      message: 'USER LEVEL $level • $title',
      child: Container(
        height: compact ? 25 : 32,
        constraints: BoxConstraints(maxWidth: compact ? 112 : 148),
        padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 6, vertical: 3),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [c1, c2, c3], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(compact ? 8 : 10),
          border: Border.all(color: rim, width: compact ? 1 : 1.4),
          boxShadow: [BoxShadow(color: rim.withOpacity(.34), blurRadius: compact ? 4 : 7, offset: const Offset(0, 2))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: emblemSize, height: emblemSize,
            child: imageUrl.isEmpty
                ? Icon(Icons.workspace_premium_rounded, color: Colors.white, size: emblemSize - 1)
                : Image.network(imageUrl, fit: BoxFit.contain, filterQuality: FilterQuality.high,
                    errorBuilder: (_, __, ___) => Icon(Icons.workspace_premium_rounded, color: Colors.white, size: emblemSize - 1)),
          ),
          SizedBox(width: compact ? 3 : 5),
          Flexible(child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('LV $level', maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white, fontSize: compact ? 8 : 9, height: 1, fontWeight: FontWeight.w900,
                  shadows: const [Shadow(color: Colors.black87, blurRadius: 3)])),
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white, fontSize: compact ? 6 : 7, height: 1.05, fontWeight: FontWeight.w800,
                  shadows: const [Shadow(color: Colors.black87, blurRadius: 2)])),
            ],
          )),
        ]),
      ),
    );
  }
}
