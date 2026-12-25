import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Small, transparent ZOONL brand loader. It never paints a page background.
class ZoonlBrandLoader extends StatefulWidget {
  const ZoonlBrandLoader({super.key, this.size = 24, this.label, this.color, this.strokeWidth, this.value});
  final double size;
  final String? label;
  final Color? color;
  final double? strokeWidth;
  final double? value;

  @override
  State<ZoonlBrandLoader> createState() => _ZoonlBrandLoaderState();
}

class _ZoonlBrandLoaderState extends State<ZoonlBrandLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..repeat();

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayLabel = widget.label ?? 'ZOONL LIVE';
    return LayoutBuilder(builder: (context, constraints) {
      final maxWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : widget.size;
      final maxHeight = constraints.maxHeight.isFinite ? constraints.maxHeight : widget.size;
      final ringSize = math.min(widget.size, math.min(maxWidth, maxHeight)).clamp(8.0, widget.size).toDouble();
      return Semantics(
        label: widget.label ?? 'ZOONL LIVE loading',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: ringSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _rotation,
                    builder: (context, child) => Transform.rotate(
                      angle: _rotation.value * math.pi * 2,
                      child: child,
                    ),
                    child: CustomPaint(
                      size: Size.square(ringSize),
                      painter: _ZoonlRingPainter(),
                    ),
                  ),
                  Container(
                    width: ringSize * .69,
                    height: ringSize * .69,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xCC171323),
                      border: Border.all(color: Colors.white.withOpacity(.72), width: .8),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Z',
                        style: TextStyle(
                          fontSize: ringSize * .43,
                          height: 1,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          foreground: Paint()
                            ..shader = const LinearGradient(
                              colors: [Color(0xFF55E8FF), Color(0xFFB66BFF), Color(0xFFFF4FA3)],
                            ).createShader(const Rect.fromLTWH(0, 0, 30, 30)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(displayLabel, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70, fontSize: 8, fontWeight: FontWeight.w800,
                letterSpacing: .65,
              )),
          ],
        ),
      );
    });
  }
}

class _ZoonlRingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final inset = size.width * .075;
    final ringRect = rect.deflate(inset);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.2, size.width * .085)
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [
          Color(0xFF43E8FF), Color(0xFF4778FF), Color(0xFFB45CFF),
          Color(0xFFFF4E9B), Color(0xFFFFB44C), Color(0xFF43E8FF),
        ],
      ).createShader(ringRect);
    canvas.drawArc(ringRect, -.22, math.pi * 1.76, false, paint);
    final dotPaint = Paint()..color = const Color(0xFFFFFFFF);
    canvas.drawCircle(Offset(size.width * .5, inset * .55), math.max(1.2, size.width * .035), dotPaint);
  }

  @override
  bool shouldRepaint(covariant _ZoonlRingPainter oldDelegate) => false;
}
