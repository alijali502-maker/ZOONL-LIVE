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
    final value = label.toLowerCase();
    final isOwner = value.contains('owner');
    final isAdmin = value.contains('admin');
    final role = isOwner ? 'OWNER' : isAdmin ? 'ADMIN' : 'AGENCY';
    final icon = isOwner
        ? Icons.workspace_premium_rounded
        : isAdmin
            ? Icons.admin_panel_settings_rounded
            : Icons.verified_rounded;
    final id = publicId?.trim();

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFFE84FC2), Color(0xFF7955E8), Color(0xFF28B9E8)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEFE5FF), width: .7),
        boxShadow: const [
          BoxShadow(color: Color(0x337B55E8), blurRadius: 5, offset: Offset(0, 1)),
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: Colors.white, size: 12),
        const SizedBox(width: 4),
        Text(
          role,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 8,
            height: 1,
            fontWeight: FontWeight.w900,
            letterSpacing: .45,
          ),
        ),
        if (id != null && id.isNotEmpty) ...[
          const SizedBox(width: 5),
          Container(width: .7, height: 10, color: Colors.white70),
          const SizedBox(width: 5),
          Text(
            '#$id',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 8,
              height: 1,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ]),
    );
  }
}
