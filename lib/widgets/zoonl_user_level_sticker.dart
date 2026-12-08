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

  String get _shape => (row['shape_variant'] ?? 'crest').toString().toLowerCase();

  @override
  Widget build(BuildContext context) {
    final c1 = _color('c1_hex', '#0369A1');
    final c2 = _color('c2_hex', '#0F766E');
    final c3 = _color('c3_hex', '#BAE6FD');
    final rim = _color('rim_hex', '#0369A1');
    final title = (row['tier_name'] ?? 'User Level').toString();
    final file = (row['badge_file'] ?? '').toString();
    final imageUrl = file.isEmpty
        ? ''
        : Supabase.instance.client.storage.from('zoonl-live-cosmetics').getPublicUrl(file);
    final emblemSize = compact ? 18.0 : 25.0;
    final stickerHeight = compact ? 27.0 : 35.0;
    final horizontalPadding = compact ? 5.0 : 8.0;

    return Tooltip(
      message: 'USER LEVEL $level • $title',
      child: SizedBox(
        height: stickerHeight,
        child: CustomPaint(
          painter: _LevelStickerBorderPainter(shape: _shape, color: rim, stroke: compact ? 1.1 : 1.5),
          child: ClipPath(
            clipper: _LevelStickerClipper(_shape),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: compact ? 3 : 4),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [c1, c2, c3],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  stops: const [0, .52, 1],
                ),
                boxShadow: [BoxShadow(color: rim.withOpacity(.42), blurRadius: compact ? 4 : 8)],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  width: emblemSize,
                  height: emblemSize,
                  child: imageUrl.isEmpty
                      ? const SizedBox.shrink()
                      : Image.network(imageUrl, fit: BoxFit.contain, filterQuality: FilterQuality.high,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                ),
                SizedBox(width: compact ? 3 : 5),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('LV $level', maxLines: 1,
                      style: TextStyle(color: Colors.white, fontSize: compact ? 8 : 10, height: 1, fontWeight: FontWeight.w900,
                        shadows: const [Shadow(color: Colors.black87, blurRadius: 3)])),
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontSize: compact ? 5.8 : 7.2, height: 1.05, fontWeight: FontWeight.w800,
                        shadows: const [Shadow(color: Colors.black87, blurRadius: 2)])),
                  ],
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _LevelStickerClipper extends CustomClipper<Path> {
  const _LevelStickerClipper(this.shape);
  final String shape;

  @override
  Path getClip(Size s) {
    final w = s.width, h = s.height;
    final p = Path();
    switch (shape) {
      case 'shield':
        p.moveTo(w * .08, h * .08); p.lineTo(w * .92, h * .08);
        p.lineTo(w * .88, h * .62); p.quadraticBezierTo(w * .5, h * 1.08, w * .12, h * .62); p.close();
        break;
      case 'halberd':
        p.moveTo(w * .10, h * .12); p.lineTo(w * .78, h * .12); p.lineTo(w * .94, h * .5);
        p.lineTo(w * .78, h * .88); p.lineTo(w * .10, h * .88); p.lineTo(w * .20, h * .5); p.close();
        break;
      case 'wings':
        p.moveTo(0, h * .5); p.lineTo(w * .13, h * .12); p.lineTo(w * .48, h * .24);
        p.lineTo(w * .87, h * .12); p.lineTo(w, h * .5); p.lineTo(w * .87, h * .88);
        p.lineTo(w * .48, h * .76); p.lineTo(w * .13, h * .88); p.close();
        break;
      case 'scepter':
        p.moveTo(w * .12, h * .12); p.lineTo(w * .88, h * .12); p.lineTo(w * .88, h * .88);
        p.lineTo(w * .12, h * .88); p.lineTo(w * .12, h * .12); p.close();
        break;
      case 'eagle':
        p.moveTo(w * .04, h * .22); p.lineTo(w * .28, h * .08); p.lineTo(w * .5, h * .22);
        p.lineTo(w * .72, h * .08); p.lineTo(w * .96, h * .22); p.lineTo(w * .88, h * .82);
        p.lineTo(w * .5, h * .94); p.lineTo(w * .12, h * .82); p.close();
        break;
      case 'dragon':
        p.moveTo(w * .12, h * .08); p.lineTo(w * .88, h * .08); p.lineTo(w * .96, h * .5);
        p.lineTo(w * .78, h * .92); p.lineTo(w * .22, h * .92); p.lineTo(w * .04, h * .5); p.close();
        break;
      case 'phoenix':
        p.moveTo(w * .08, h * .18); p.lineTo(w * .32, h * .04); p.lineTo(w * .5, h * .22);
        p.lineTo(w * .68, h * .04); p.lineTo(w * .92, h * .18); p.lineTo(w * .82, h * .78);
        p.lineTo(w * .5, h * .96); p.lineTo(w * .18, h * .78); p.close();
        break;
      case 'blade':
      default:
        p.moveTo(w * .12, h * .08); p.lineTo(w * .88, h * .08); p.lineTo(w * .96, h * .5);
        p.lineTo(w * .88, h * .92); p.lineTo(w * .12, h * .92); p.lineTo(w * .04, h * .5); p.close();
    }
    return p;
  }

  @override
  bool shouldReclip(covariant _LevelStickerClipper oldClipper) => oldClipper.shape != shape;
}

class _LevelStickerBorderPainter extends CustomPainter {
  const _LevelStickerBorderPainter({required this.shape, required this.color, required this.stroke});
  final String shape;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _LevelStickerClipper(shape).getClip(size).shift(const Offset(0, 0));
    final paint = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = stroke;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _LevelStickerBorderPainter old) =>
      old.shape != shape || old.color != color || old.stroke != stroke;
}
