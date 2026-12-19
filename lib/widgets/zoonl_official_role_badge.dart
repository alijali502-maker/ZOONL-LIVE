import 'package:flutter/material.dart';

class ZoonlOfficialRoleBadge extends StatelessWidget {
  const ZoonlOfficialRoleBadge({
    super.key,
    required this.label,
    this.publicId,
  });

  final String label;
  final String? publicId;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFFE84FC2), Color(0xFF7955E8), Color(0xFF28B9E8)],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFFFE6FF), width: 1.25),
        boxShadow: const [
          BoxShadow(color: Color(0x557B55E8), blurRadius: 10, offset: Offset(0, 3)),
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 25,
          height: 25,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFF2B8), Color(0xFFFF83D5), Color(0xFF7DEBFF)],
            ),
            border: Border.all(color: Colors.white, width: 1.4),
            boxShadow: const [BoxShadow(color: Color(0x66512D9A), blurRadius: 5)],
          ),
          child: const Text('ZA', style: TextStyle(
            color: Color(0xFF49316D), fontSize: 10, fontWeight: FontWeight.w900,
            letterSpacing: -.7,
          )),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900),
        )),
        if (publicId != null && publicId!.trim().isNotEmpty) ...[
          const SizedBox(width: 5),
          Container(width: 1, height: 15, color: Colors.white70),
          const SizedBox(width: 5),
          Text('#${publicId!.trim()}', style: const TextStyle(
            color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900,
          )),
        ],
      ]),
    );
  }
}
