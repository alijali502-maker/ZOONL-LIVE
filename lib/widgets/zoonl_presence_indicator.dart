import 'package:flutter/material.dart';

class ZoonlPresenceAvatar extends StatefulWidget {
  const ZoonlPresenceAvatar({super.key, required this.avatarUrl, this.radius = 28, this.isLive = false, this.isOnline = false});
  final String avatarUrl;
  final double radius;
  final bool isLive;
  final bool isOnline;
  @override
  State<ZoonlPresenceAvatar> createState() => _ZoonlPresenceAvatarState();
}

class _ZoonlPresenceAvatarState extends State<ZoonlPresenceAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1050))..repeat(reverse: true);
  @override
  void dispose() { _pulse.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final active = widget.isLive || widget.isOnline;
    final color = widget.isLive ? const Color(0xFFFF304F) : const Color(0xFF31D69A);
    return AnimatedBuilder(animation: _pulse, builder: (context, child) {
      final t = _pulse.value;
      return SizedBox(width: widget.radius * 2 + 12, height: widget.radius * 2 + 12, child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
        if (active) Container(width: widget.radius * 2 + (widget.isLive ? 8 : 5) * t, height: widget.radius * 2 + (widget.isLive ? 8 : 5) * t,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color.withOpacity(.45 + .5 * t), width: widget.isLive ? 3 : 2), boxShadow: [BoxShadow(color: color.withOpacity(.25 + .35 * t), blurRadius: 8 + 7 * t)])),
        CircleAvatar(radius: widget.radius, backgroundColor: const Color(0xFF52657A),
          backgroundImage: widget.avatarUrl.startsWith('http') ? NetworkImage(widget.avatarUrl) : null,
          child: widget.avatarUrl.startsWith('http') ? null : const Icon(Icons.person, color: Colors.white)),
        if (widget.isLive) Positioned(bottom: -2, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9), border: Border.all(color: Colors.white, width: 1.2)),
          child: const Text('LIVE', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900)))),
        if (widget.isOnline && !widget.isLive) Positioned(right: 0, bottom: 0, child: Container(width: 12, height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.6)))),
      ]));
    });
  }
}

class ZoonlPresencePulse extends StatefulWidget {
  const ZoonlPresencePulse({super.key, required this.isLive, required this.isOnline, this.lastSeenAt, this.liveEndedAt, this.dark = false});
  final bool isLive, isOnline, dark;
  final String? lastSeenAt, liveEndedAt;
  @override
  State<ZoonlPresencePulse> createState() => _ZoonlPresencePulseState();
}

class _ZoonlPresencePulseState extends State<ZoonlPresencePulse> with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 760))..repeat();
  @override
  void dispose() { _wave.dispose(); super.dispose(); }
  String _age(String? raw) {
    final d = DateTime.tryParse(raw ?? '');
    if (d == null) return 'Time unavailable';
    final age = DateTime.now().toUtc().difference(d.toUtc());
    if (age.inDays > 0) return '${age.inDays}d';
    if (age.inHours > 0) return '${age.inHours}h';
    if (age.inMinutes > 0) return '${age.inMinutes}m';
    return '${age.inSeconds}s';
  }
  @override
  Widget build(BuildContext context) {
    final live = widget.isLive, online = widget.isOnline;
    final color = live ? const Color(0xFFFF405D) : online ? const Color(0xFF39D99A) : (widget.dark ? Colors.white60 : const Color(0xFF778397));
    final label = live ? 'LIVE' : online ? 'ONLINE' : 'OFFLINE • ${_age(widget.lastSeenAt)} ago';
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: .5)),
      if (live || online) ...[
        const SizedBox(width: 7),
        AnimatedBuilder(animation: _wave, builder: (_, __) => SizedBox(width: 22, height: 16, child: Row(
          crossAxisAlignment: CrossAxisAlignment.center, mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(4, (i) {
            final phase = (_wave.value + i * .19) % 1;
            final h = 4 + 10 * (phase < .5 ? phase * 2 : (1 - phase) * 2);
            return Container(width: 3, height: h, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)));
          }),
        ))),
      ] else if (widget.liveEndedAt != null) ...[
        const SizedBox(width: 6),
        Text('Live ended ${_age(widget.liveEndedAt)} ago', style: TextStyle(color: color.withOpacity(.8), fontSize: 10)),
      ],
    ]);
  }
}
