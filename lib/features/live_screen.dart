import '../core/zoonl_brand_loader.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import '../camera_studio/zoonl_beauty_track_processor.dart';
import '../event_control_screen.dart';
import '../public_user_profile_screen.dart';
import '../streamer_progress_screen.dart';
import '../core/zoonl_theme.dart';
import 'package:livekit_client/livekit_client.dart'
    show Room, RoomOptions, VideoTrack, VideoTrackRenderer, VideoViewFit, LocalVideoTrack, LocalAudioTrack, LocalVideoTrackExt, CameraPosition, CameraCaptureOptions, EventsListener, RoomEvent, RoomReconnectingEvent, RoomReconnectedEvent, RoomAttemptReconnectEvent, RoomDisconnectedEvent;
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart' show VideoPlayer, VideoPlayerController;
import 'package:url_launcher/url_launcher.dart';
import 'package:just_audio/just_audio.dart' show AudioPlayer, ProcessingState;

import 'pk_battle_screen.dart';
import '../camera_studio/zoonl_beauty_engine.dart';
import '../widgets/zoonl_user_level_sticker.dart';
import '../widgets/zoonl_official_role_badge.dart';

// Tables used: live_rooms (owner_id, room_name, is_live) and
// chat_messages (room_id, sender_id, message).


const String _audioSeatChairAssetUrl = 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Profile%20frame%20live%20broad/1797410711566.png';
const String _liveStarDisplayAssetUrl = 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Profile%20frame%20live%20broad/1797446096086.png';

const Map<String, String> _audioThemeImageUrls = <String, String>{
  'aurora': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/1797062569734.jpg',
  'rose_garden': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/1797062543223.jpg',
  'moonlight': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/1797062565899.jpg',
  'golden_palace': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/1797062574500.jpg',
  'waterfall': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/1797062642981.jpg',
  'ocean_dream': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/1797062673397.jpg',
  'sakura': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/1797062693359.jpg',
  'starfall': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/1797062842946.jpg',
  'rainy_window': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/file_0000000079e08208aad0653be6c068de.png',
  'butterfly': 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Audio%20background/file_0000000083088208aa11d94d1f9111f8.png',
};

class _AudioSeatChairPainter extends CustomPainter {
  const _AudioSeatChairPainter({required this.occupied});
  final bool occupied;

  @override
  void paint(Canvas canvas, Size size) {
    final shell = occupied
        ? const [ui.Color(0xFFFFEAB7), ui.Color(0xFFC98543), ui.Color(0xFF71402B)]
        : const [ui.Color(0xFFF0E6FF), ui.Color(0xFFAA8BCF), ui.Color(0xFF51396F)];
    final cushion = occupied
        ? const [ui.Color(0xFFFFF6DA), ui.Color(0xFFE0AD68), ui.Color(0xFFA96038)]
        : const [ui.Color(0xFFFFF9FF), ui.Color(0xFFD2BDEB), ui.Color(0xFF8060A5)];
    Paint gradientPaint(Rect rect, List<ui.Color> colors) => Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ).createShader(rect);
    final outline = Paint()
      ..color = const ui.Color(0xFFFFEBC8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15;
    final shadow = Paint()
      ..color = const ui.Color(0x55000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    canvas.drawOval(const Rect.fromLTWH(13, 62, 50, 7), shadow);

    final legPaint = gradientPaint(const Rect.fromLTWH(15, 51, 46, 18),
      const [ui.Color(0xFFFFE2A0), ui.Color(0xFF9A6339), ui.Color(0xFF553629)]);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(20, 55, 6, 13), const Radius.circular(2)), legPaint);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(50, 55, 6, 13), const Radius.circular(2)), legPaint);

    final back = RRect.fromRectAndRadius(
      const Rect.fromLTWH(14, 3, 48, 48),
      const Radius.circular(18),
    );
    canvas.drawShadow(Path()..addRRect(back), const ui.Color(0x99000000), 7, true);
    canvas.drawRRect(back, gradientPaint(back.outerRect, shell));
    canvas.drawRRect(back, outline);

    final backInset = RRect.fromRectAndRadius(
      const Rect.fromLTWH(19, 9, 38, 35),
      const Radius.circular(14),
    );
    canvas.drawRRect(backInset, gradientPaint(backInset.outerRect, cushion));
    canvas.drawRRect(backInset, Paint()
      ..color = const ui.Color(0x88FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1);
    final shine = Paint()
      ..color = const ui.Color(0x99FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final shinePath = Path()
      ..moveTo(24, 11)
      ..quadraticBezierTo(38, 5, 52, 11);
    canvas.drawPath(shinePath, shine);

    final leftArm = RRect.fromRectAndRadius(
      const Rect.fromLTWH(4, 34, 18, 27),
      const Radius.circular(9),
    );
    final rightArm = RRect.fromRectAndRadius(
      const Rect.fromLTWH(54, 34, 18, 27),
      const Radius.circular(9),
    );
    canvas.drawRRect(leftArm, shadow);
    canvas.drawRRect(rightArm, shadow);
    canvas.drawRRect(leftArm, gradientPaint(leftArm.outerRect, shell));
    canvas.drawRRect(rightArm, gradientPaint(rightArm.outerRect, shell));
    canvas.drawRRect(leftArm, outline);
    canvas.drawRRect(rightArm, outline);

    final seat = RRect.fromRectAndRadius(
      const Rect.fromLTWH(14, 40, 48, 21),
      const Radius.circular(10),
    );
    canvas.drawRRect(seat, shadow);
    canvas.drawRRect(seat, gradientPaint(seat.outerRect, cushion));
    canvas.drawRRect(seat, outline);

    final seatHighlight = RRect.fromRectAndRadius(
      const Rect.fromLTWH(19, 42, 38, 13),
      const Radius.circular(7),
    );
    canvas.drawRRect(seatHighlight, Paint()
      ..color = const ui.Color(0x44FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1);

    final jewel = Path()
      ..moveTo(38, 18)
      ..lineTo(43, 23)
      ..lineTo(38, 28)
      ..lineTo(33, 23)
      ..close();
    canvas.drawPath(jewel, Paint()..color = const ui.Color(0xFFFFF0C6));
    canvas.drawPath(jewel, Paint()
      ..color = occupied ? const ui.Color(0xFF9C5B31) : const ui.Color(0xFF74518F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1);
    final rivet = Paint()..color = const ui.Color(0xFFFFF0C6);
    canvas.drawCircle(const Offset(12, 45), 1.2, rivet);
    canvas.drawCircle(const Offset(64, 45), 1.2, rivet);
  }

  @override
  bool shouldRepaint(covariant _AudioSeatChairPainter oldDelegate) =>
      oldDelegate.occupied != occupied;
}

class _AudioRoomThemeBackdrop extends StatefulWidget {
  const _AudioRoomThemeBackdrop({required this.themeCode, required this.child});
  final String themeCode;
  final Widget child;

  @override
  State<_AudioRoomThemeBackdrop> createState() => _AudioRoomThemeBackdropState();
}

class _AudioRoomThemeBackdropState extends State<_AudioRoomThemeBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  )..repeat();

  static const Map<String, List<ui.Color>> _palettes = {
    'aurora': [ui.Color(0xFF8DCFE3), ui.Color(0xFF9E8BD1), ui.Color(0xFF5D83A7)],
    'rose_garden': [ui.Color(0xFFEA9DC1), ui.Color(0xFFB17BAF), ui.Color(0xFF795B91)],
    'moonlight': [ui.Color(0xFF8EBDE6), ui.Color(0xFF9F9BDF), ui.Color(0xFF657CA8)],
    'golden_palace': [ui.Color(0xFFF0C47E), ui.Color(0xFFCE9BB5), ui.Color(0xFF8B6F9C)],
    'waterfall': [ui.Color(0xFF83D6CC), ui.Color(0xFF79B6D3), ui.Color(0xFF5A8FAF)],
    'ocean_dream': [ui.Color(0xFF76C7E4), ui.Color(0xFF739ED5), ui.Color(0xFF5A78B2)],
    'sakura': [ui.Color(0xFFF1A9C8), ui.Color(0xFFCC94CE), ui.Color(0xFF8C75B2)],
    'starfall': [ui.Color(0xFF8CBCEB), ui.Color(0xFF9A8BD2), ui.Color(0xFF675D9F)],
    'rainy_window': [ui.Color(0xFFA5CFE3), ui.Color(0xFF91AEDA), ui.Color(0xFF687FAE)],
    'butterfly': [ui.Color(0xFF8FD8CC), ui.Color(0xFFC39DD8), ui.Color(0xFFE9B5D1)],
    'crystal_cave': [ui.Color(0xFFABC5EF), ui.Color(0xFFC0A9E6), ui.Color(0xFF83C8D5)],
    'neon_city': [ui.Color(0xFFD49DE7), ui.Color(0xFF8DB6E7), ui.Color(0xFFE7A7D3)],
    'cloud_dream': [ui.Color(0xFFC4DDF5), ui.Color(0xFFC8B7E8), ui.Color(0xFFECC5E1)],
    'ember_glow': [ui.Color(0xFFECA97C), ui.Color(0xFFCC91B1), ui.Color(0xFFA779B4)],
    'love_lights': [ui.Color(0xFFF0A6C4), ui.Color(0xFFC49ADA), ui.Color(0xFF8EA8E3)],
  };

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _palettes[widget.themeCode] ?? _palettes['aurora']!;
    final imageUrl = _audioThemeImageUrls[widget.themeCode] ??
        _audioThemeImageUrls['aurora']!;
    return AnimatedBuilder(
      animation: _motion,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          Image.network(
            imageUrl,
            fit: BoxFit.cover,
            alignment: Alignment.center,
            errorBuilder: (_, __, ___) => DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                ),
              ),
            ),
          ),
          const ColoredBox(color: ui.Color(0x330B0813)),
          CustomPaint(
            painter: _AudioThemePainter(
              themeCode: widget.themeCode,
              phase: _motion.value,
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _AudioThemePainter extends CustomPainter {
  const _AudioThemePainter({required this.themeCode, required this.phase});
  final String themeCode;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    final isWater = themeCode == 'waterfall' || themeCode == 'ocean_dream' ||
        themeCode == 'rainy_window';
    final isWarm = themeCode == 'rose_garden' || themeCode == 'sakura' ||
        themeCode == 'love_lights' || themeCode == 'ember_glow';
    final particleColor = isWater
        ? const ui.Color(0x8878E9F2)
        : isWarm ? const ui.Color(0x99FFC1D9) : const ui.Color(0x99FFE8A6);

    for (var i = 0; i < 34; i++) {
      final seed = i * 37.0;
      final x = ((seed * 13.7) % 100) / 100 * size.width;
      final travel = (phase + (i * 0.071)) % 1.0;
      final y = isWater
          ? ((travel * (size.height + 30)) - 15)
          : (size.height * (1 - travel));
      final drift = math.sin((phase * math.pi * 2) + i) * 13;
      final radius = 1.5 + (i % 4) * 1.1;
      paint.color = particleColor.withOpacity(0.25 + (i % 5) * 0.11);
      canvas.drawCircle(Offset(x + drift, y), radius, paint);
    }

    if (isWater) {
      final wavePaint = Paint()
        ..color = const ui.Color(0x447FE8F4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2;
      for (var row = 0; row < 5; row++) {
        final path = Path();
        final baseY = size.height * (0.58 + row * 0.075);
        path.moveTo(0, baseY);
        for (var x = 0.0; x <= size.width; x += 12) {
          final y = baseY + math.sin((x / 42) + phase * math.pi * 2 + row) * 7;
          path.lineTo(x, y);
        }
        canvas.drawPath(path, wavePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AudioThemePainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.themeCode != themeCode;
}

class _LiveGiftMedia extends StatefulWidget {
  const _LiveGiftMedia({required this.url, required this.size});
  final String url;
  final double size;

  @override
  State<_LiveGiftMedia> createState() => _LiveGiftMediaState();
}

class _LiveGiftMediaState extends State<_LiveGiftMedia> {
  VideoPlayerController? _controller;
  bool _failed = false;

  bool get _isVideo {
    final path = widget.url.toLowerCase().split('?').first;
    return path.endsWith('.mp4') || path.endsWith('.webm') ||
        path.endsWith('.mov') || path.endsWith('.m4v');
  }

  @override
  void initState() {
    super.initState();
    if (_isVideo) _initializeVideo();
  }

  Future<void> _initializeVideo() async {
    final controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller = controller;
    try {
      await controller.initialize();
      await controller.setLooping(false);
      await controller.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void didUpdateWidget(covariant _LiveGiftMedia oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _controller?.dispose();
      _controller = null;
      _failed = false;
      if (_isVideo) _initializeVideo();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_isVideo && controller != null && controller.value.isInitialized && !_failed) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: controller.value.size.width,
            height: controller.value.size.height,
            child: VideoPlayer(controller),
          ),
        ),
      );
    }
    if (!_isVideo || _failed) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: Image.network(widget.url, fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard, color: ui.Color(0xFFB9AEFF), size: 38)),
      );
    }
    return SizedBox(width: widget.size, height: widget.size,
      child: const Center(child: ZoonlBrandLoader(strokeWidth: 2)));
  }
}

class _SeatEmojiPlayback extends StatefulWidget {
  const _SeatEmojiPlayback({
    super.key,
    required this.imageUrl,
    required this.displayName,
    required this.size,
  });

  final String imageUrl;
  final String displayName;
  final double size;

  @override
  State<_SeatEmojiPlayback> createState() => _SeatEmojiPlaybackState();
}

class _SeatEmojiPlaybackState extends State<_SeatEmojiPlayback>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  String get _kind {
    final name = widget.displayName.toLowerCase();
    if (RegExp(r'cry|tear|sad|sob').hasMatch(name)) return 'cry';
    if (RegExp(r'laugh|lol|funny|happy|smile').hasMatch(name)) return 'laugh';
    if (RegExp(r'clap|applause|bravo').hasMatch(name)) return 'clap';
    if (RegExp(r'heart|love|kiss|rose').hasMatch(name)) return 'love';
    if (RegExp(r'crown|king|queen|royal|prime|svip|vvip').hasMatch(name)) return 'royal';
    if (RegExp(r'dragon|phoenix|fire|flame').hasMatch(name)) return 'fire';
    return 'sparkle';
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kind = _kind;
    return AnimatedBuilder(
      animation: _motion,
      builder: (context, _) {
        final t = _motion.value;
        final wave = math.sin(t * math.pi * 2);
        double dx = 0;
        double dy = 0;
        double scale = 1;
        double angle = 0;
        switch (kind) {
          case 'cry':
            dy = math.sin(t * math.pi * 2) * 1.5;
            scale = 1 + (math.sin(t * math.pi * 4).abs() * .035);
            break;
          case 'laugh':
            dy = -math.sin(t * math.pi * 4).abs() * 4;
            angle = wave * .035;
            scale = 1 + math.sin(t * math.pi * 4).abs() * .07;
            break;
          case 'clap':
            scale = 1 + math.sin(t * math.pi * 4).abs() * .10;
            angle = wave * .045;
            break;
          case 'love':
            dy = -math.sin(t * math.pi * 2) * 3;
            scale = 1 + math.sin(t * math.pi * 2).abs() * .045;
            break;
          case 'royal':
            scale = 1 + math.sin(t * math.pi * 2).abs() * .055;
            break;
          case 'fire':
            dy = -math.sin(t * math.pi * 4).abs() * 2.5;
            scale = 1 + math.sin(t * math.pi * 4).abs() * .075;
            angle = wave * .025;
            break;
          default:
            dy = -math.sin(t * math.pi * 2) * 2;
            scale = 1 + math.sin(t * math.pi * 2).abs() * .04;
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _SeatEmojiEffectPainter(kind: kind, phase: t),
            ),
            Center(
              child: Transform.translate(
                offset: Offset(dx, dy),
                child: Transform.rotate(
                  angle: angle,
                  child: Transform.scale(
                    scale: scale,
                    child: Image.network(
                      widget.imageUrl,
                      width: widget.size,
                      height: widget.size,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SeatEmojiEffectPainter extends CustomPainter {
  const _SeatEmojiEffectPainter({required this.kind, required this.phase});

  final String kind;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final symbols = switch (kind) {
      'cry' => const ['💧', '💦', '💧'],
      'laugh' => const ['✨', '😂', '✨'],
      'clap' => const ['👏', '✦', '👏'],
      'love' => const ['♥', '♥', '♥'],
      'royal' => const ['✦', '♛', '✧'],
      'fire' => const ['🔥', '✦', '🔥'],
      _ => const ['✦', '✨', '✧'],
    };
    for (var i = 0; i < symbols.length; i++) {
      final progress = (phase + i * .34) % 1.0;
      final x = size.width * (.12 + i * .36) +
          math.sin((phase + i) * math.pi * 2) * 3;
      final y = size.height * (kind == 'cry' ? (.12 + progress * .78) : (.72 - progress * .58));
      final opacity = (math.sin(progress * math.pi) * .9).clamp(.12, .9).toDouble();
      final fontSize = kind == 'love' || kind == 'fire' ? 10.0 : 9.0;
      final painter = TextPainter(
        text: TextSpan(
          text: symbols[i],
          style: TextStyle(fontSize: fontSize, color: Colors.white.withOpacity(opacity)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, Offset(x - painter.width / 2, y - painter.height / 2));
    }

    if (kind == 'royal' || kind == 'sparkle') {
      final glow = Paint()
        ..color = const ui.Color(0xFFFFE5A3).withOpacity(.18 + .18 * math.sin(phase * math.pi * 2).abs())
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      canvas.drawCircle(Offset(size.width / 2, size.height / 2),
          size.shortestSide * (.39 + .035 * math.sin(phase * math.pi * 2)), glow);
    }
  }

  @override
  bool shouldRepaint(covariant _SeatEmojiEffectPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.kind != kind;
}
const List<ui.Color> _audioSeatIndicatorColors = <ui.Color>[
  ui.Color(0xFF43E8D1),
  ui.Color(0xFFFF70B7),
  ui.Color(0xFF79A7FF),
  ui.Color(0xFFFFC45E),
  ui.Color(0xFFB58AFF),
  ui.Color(0xFF7DE477),
  ui.Color(0xFFFF8068),
  ui.Color(0xFF55D8FF),
  ui.Color(0xFFE88BFF),
  ui.Color(0xFFC8EF68),
  ui.Color(0xFFFF9C55),
  ui.Color(0xFF78F0B5),
];

const List<ui.Color> _audioSeatIndicatorSecondaryColors = <ui.Color>[
  ui.Color(0xFFFFC85A), ui.Color(0xFF6FFFF0), ui.Color(0xFFFF83D0),
  ui.Color(0xFFFFE27A), ui.Color(0xFF70F4FF), ui.Color(0xFFFFA0D8),
  ui.Color(0xFF78FFF0), ui.Color(0xFFFFD36A), ui.Color(0xFF86B7FF),
  ui.Color(0xFFFFB5F0), ui.Color(0xFF8CFFE0), ui.Color(0xFFFFD18A),
];

class _AudioSeatActivityRing extends StatefulWidget {
  const _AudioSeatActivityRing({
    required this.active,
    required this.accent,
    required this.secondary,
    required this.child,
  });
  final bool active;
  final ui.Color accent;
  final ui.Color secondary;
  final Widget child;

  @override
  State<_AudioSeatActivityRing> createState() => _AudioSeatActivityRingState();
}

class _AudioSeatActivityRingState extends State<_AudioSeatActivityRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 1150),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _wave.repeat();
  }

  @override
  void didUpdateWidget(covariant _AudioSeatActivityRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_wave.isAnimating) _wave.repeat();
    if (!widget.active && _wave.isAnimating) {
      _wave.stop();
      _wave.value = 0;
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _wave,
      child: widget.child,
      builder: (context, child) {
        final progress = widget.active ? _wave.value : 0.0;
        return SizedBox(
          width: 88,
          height: 86,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (widget.active)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _AudioSeatRisingLightPainter(
                      color: widget.accent,
                      secondary: widget.secondary,
                      progress: progress,
                    ),
                  ),
                ),
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: widget.active
                      ? [
                          BoxShadow(
                            color: widget.accent.withOpacity(.76),
                            blurRadius: 11 + 10 * math.sin(progress * math.pi),
                            spreadRadius: 2.2 + 2.8 * math.sin(progress * math.pi),
                          ),
                          BoxShadow(
                            color: widget.secondary.withOpacity(.52),
                            blurRadius: 16,
                            spreadRadius: 2.5,
                          ),
                          BoxShadow(
                            color: widget.accent.withOpacity(.30),
                            blurRadius: 22,
                            spreadRadius: 4,
                          ),
                        ]
                      : const [],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: child,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AudioSeatRisingLightPainter extends CustomPainter {
  const _AudioSeatRisingLightPainter({
    required this.color,
    required this.secondary,
    required this.progress,
  });

  final ui.Color color;
  final ui.Color secondary;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final center = Offset(size.width / 2, size.height / 2);
    canvas.save();
    canvas.clipPath(Path()..addOval(bounds));

    final baseGlow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, 1),
        radius: 1.05,
        colors: [
          color.withOpacity(.48),
          secondary.withOpacity(.20),
          color.withOpacity(0),
        ],
        stops: const [0, .48, 1],
      ).createShader(bounds);
    canvas.drawOval(bounds, baseGlow);

    for (var i = 0; i < 3; i++) {
      final phase = (progress + i * .31) % 1.0;
      final y = size.height * (.94 - phase * .68);
      final envelope = math.sin(phase * math.pi);
      if (envelope <= 0) continue;

      final wavePath = Path()
        ..moveTo(-3, y + 2)
        ..cubicTo(
          size.width * .22, y - 8 - 3 * envelope,
          size.width * .68, y + 8 + 3 * envelope,
          size.width + 3, y - 2,
        );
      final glowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..color = (i.isEven ? color : secondary).withOpacity(.30 * envelope)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawPath(wavePath, glowPaint);

      final linePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.1
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            (i.isEven ? color : secondary).withOpacity(0),
            (i.isEven ? color : secondary).withOpacity(envelope),
            (i.isEven ? secondary : color).withOpacity(.98 * envelope),
            Colors.white.withOpacity(.88 * envelope),
            (i.isEven ? color : secondary).withOpacity(0),
          ],
          stops: const [0, .24, .52, .76, 1],
        ).createShader(bounds);
      canvas.drawPath(wavePath, linePaint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AudioSeatRisingLightPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.secondary != secondary ||
      oldDelegate.progress != progress;
}

class LiveScreen extends StatefulWidget {
  final String userName;
  final String userId;

  // null = you go live as Host. A room id = you watch as Viewer.
  final String? joinRoomId;
  final String roomType;
  final int? initialPkBattleId;

  const LiveScreen({
    super.key,
    required this.userName,
    required this.userId,
    this.joinRoomId,
    this.roomType = 'video',
    this.initialPkBattleId,
  });

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  final SupabaseClient _supabase = Supabase.instance.client;

  bool get _isHost => widget.joinRoomId == null;

  bool _isLive = false;
  bool _busy = false;
  bool _initialPkOpened = false;
  bool _microphoneEnabled = true;
  bool _cameraEnabled = true;
  bool _frontLiveCamera = true;
  bool _chatEnabled = true;
  bool _hostSeen = false;
  late String _selectedRoomType = widget.roomType;
  LocalVideoTrack? _previewVideoTrack;
  ZoonlBeautyTrackProcessor? _previewBeautyProcessor;
  bool _previewLoading = false;
  bool _frontCamera = true;
  String? _previewError;
  String _audioThemeCode = 'aurora';
  bool _audioThemeLoading = false;
  List<Map<String, dynamic>> _audioThemeCatalog = <Map<String, dynamic>>[];
  final Set<String> _audioThemeUnlocked = <String>{
    'aurora', 'rose_garden', 'moonlight', 'golden_palace',
  };
  String _previewFilter = 'Natural';
  bool _filterConfirmed = true;
  bool _showPreliveFilters = false;
  bool _preliveFilterEnabled = false;
  double _filterStrength = 0.35;
  double _beautySmoothing = 0.55;
  double _beautyWhitening = 0.45;
  double _beautyGlow = 0.15;
  double _beautyWarmth = 0.0;
  double _beautyLipstick = 0.0;
  double _beautyBlush = 0.0;
  double _beautyEyeshadow = 0.0;
  double _beautyEyeliner = 0.0;
  double _beautyEyeBrightness = 0.0;
  final ImagePicker _roomPosterPicker = ImagePicker();
  XFile? _roomPosterFile;
  String? _roomPosterUrl;
  bool _posterUploading = false;
  List<String> _previewFilters = <String>['Natural'];
  Map<String, String> _previewFilterIdsByName = <String, String>{'Natural': ''};

  String? _roomId;
  String? _roomOwnerId;
  String _roomName = '';
  int _audioSeatCapacity = 10;
  bool _audioPartnerSeatsEnabled = false;

  RealtimeChannel? _channel;
  RealtimeChannel? _pkInviteChannel;
  bool _pkInviteDialogShown = false;
  final Set<int> _handledPkInvitationIds = <int>{};
  Room? _lk;
  EventsListener<RoomEvent>? _lkEvents;
  Timer? _liveKitReconnectTimer;
  bool _liveKitReconnectInFlight = false;
  int _liveKitReconnectAttempts = 0;
  bool _liveKitReconnecting = false;
  Timer? _realtimeRecoveryTimer;
  bool _realtimeSubscribed = false;
  bool _realtimeRecoveryPaused = false;
  bool _authoritativeRefreshInFlight = false;
  int _realtimeRecoveryAttempts = 0;
  ZoonlBeautyTrackProcessor? _liveBeautyProcessor;
  Timer? _guestPoller;
  Timer? _chatSvipRefreshTimer;
  bool _isGuest = false;
  bool _leavingGuest = false;
  bool _guestAudioAllowed = true;
  bool _guestVideoAllowed = true;
  bool _guestInviteDialogShown = false;
  String? _guestSeatId;
  List<Map<String, dynamic>> _guestSeats = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _seatEmojis = <Map<String, dynamic>>[];
  bool _seatEmojiLoading = false;
  final Map<int, int> _activeSeatEmojiIds = <int, int>{};
  final Map<int, int> _lastSeatEmojiIds = <int, int>{};
  final Map<int, String> _lastSeatEmojiUpdatedAt = <int, String>{};
  final Map<int, Timer> _seatEmojiTimers = <int, Timer>{};
  bool _callRequestDialogShown = false;
  bool _audioSeatConnecting = false;
  bool _guestRefreshInFlight = false;
  int _missingOwnSeatSnapshots = 0;
  bool _guestCallOpen = false;
  List<Map<String, dynamic>> _pendingCallRequests = <Map<String, dynamic>>[];
  int? _outgoingPkBattleId;
  bool _openingOutgoingPk = false;
  bool _privateRoom = false;
  bool _lockedRoom = false;
  bool _giftLoading = false;
  List<Map<String, dynamic>> _giftCatalog = <Map<String, dynamic>>[];
  Map<String, dynamic>? _giftBanner;
  final Map<String, Map<String, dynamic>> _seatGiftOverlays = <String, Map<String, dynamic>>{};
  Timer? _seatGiftOverlayTimer;
  Timer? _giftBannerTimer;
  Timer? _entryBannerTimer;
  Timer? _liveSessionHeartbeatTimer;
  String? _entryBannerName;
  String? _entryBannerEffect;
  String? _entryBannerMedia;
  AudioPlayer? _giftAudioPlayer;
  AudioPlayer? _roomMusicPlayer;
  List<Map<String, dynamic>> _roomMusicPlaylist = <Map<String, dynamic>>[];
  int _roomMusicIndex = 0;
  String? _roomMusicCurrentUrl;
  bool _roomMusicPlaying = false;
  bool _roomMusicBusy = false;
  bool _roomMusicAutoAdvanceBusy = false;
  bool _roomMusicListenerAttached = false;
  double _roomMusicVolume = 0.75;
  int _hostLevel = 1;
  int _hostStarDailyCoins = 0;
  int _hostStarCount = 0;
  int _hostDiamondBalance = 0;
  List<Map<String, dynamic>> _viewerPreviewProfiles = <Map<String, dynamic>>[];
  bool _loadingViewerPreview = false;
  static const List<int> _starThresholds = <int>[10000, 50000, 200000, 1000000, 2000000];
  static const List<ui.Color> _starColors = <ui.Color>[ui.Color(0xFF42C7FF), ui.Color(0xFF56E39B), ui.Color(0xFFB68AFF), ui.Color(0xFFFF6F75), ui.Color(0xFFFFD66E)];
  String _hostDisplayName = '';
  String _hostZoonlId = '';
  String? _hostAvatarUrl;
  String _hostFrameUrl = '';
  bool _hostIsOwner = false;
  String _hostOfficialRoleLabel = '';
  String _hostOfficialRoleId = '';
  String? _myAvatarUrl;
  String _myFrameUrl = '';
  bool _isTrustedOwner = false;
  bool get _canUsePrivateRooms => _isTrustedOwner || _hostLevel >= 10;

  final TextEditingController _titleController =
      TextEditingController();
  final TextEditingController _messageController =
      TextEditingController();
  final FocusNode _liveChatFocus = FocusNode();
  bool _chatComposerOpen = false;

  final List<Map<String, dynamic>> _messages = [];
  final Set<String> _seenMessageIds = {};
  final Set<String> _seenGiftTransactionIds = {};
  DateTime? _lastGiftSyncAt;
  final Map<String, String> _chatBadges = {};
  final Map<String, int> _chatLevels = {};
  final Map<String, String> _chatNames = {};
  final Map<String, String> _chatAvatars = {};
  final Map<String, String> _chatTiers = {};
  final Map<String, List<String>> _chatMemberships = {};
  final Map<String, String> _chatColorHex = {};
  final Map<String, String> _chatFrameMedia = {};
  final Map<String, String> _chatLevelBadgeImages = {};
  final Map<String, Map<String, dynamic>> _chatLevelSpecs = {};
  final Set<String> _chatFollowing = <String>{};
  bool _canModerateChat = false;
  bool _isZoonlOwner = false;
  String? _roomModeratorRole;

  String? get _myId => _supabase.auth.currentUser?.id;

  static const List<String> _levelStickers = <String>[
    '🌱 ROOKIE', '💠 RISING', '🦅 FALCON', '🦁 JUNGLE LORD', '🏰 PALACE DUKE',
    '💎 MILLIONAIRE', '🔥 SULTAN FIRE', '👑 ROYAL KING', '💖 HEART EMPEROR', '🏆 SUPREME LEGEND',
  ];

  String get _liveLevelSticker {
    final index = ((_hostLevel - 1) ~/ 10).clamp(0, _levelStickers.length - 1).toInt();
    return _levelStickers[index];
  }

  @override
  void initState() {
    super.initState();
    unawaited(const MethodChannel('zoonl_beauty_native').invokeMethod<void>(
      'keepScreenOn', <String, Object?>{'enabled': true},
    ).catchError((_) {}));
    _chatSvipRefreshTimer = Timer.periodic(const Duration(minutes: 1), (_) => _refreshChatSvipBadges());
    unawaited(_loadChatModerationAccess());
    unawaited(_subscribePkInvitations());
    if (!_isHost) {
      _busy = true;
      _joinAsViewer();
    } else {
      if (_selectedRoomType == 'video') unawaited(_initializePreviewCamera());
      unawaited(_loadLastRoomPoster());
    }
    if (_isHost) unawaited(_loadMyLevel());
    if (_isHost) unawaited(_loadAudioThemeCatalog());
    if (_selectedRoomType == 'audio') unawaited(_loadSeatEmojis());
    // Realtime seat/request events are the fast path; this slower snapshot
    // remains as a safety net for missed events and providers that drop sockets.
    _guestPoller = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _refreshGuestState(),
    );
  }




  Future<void> _loadAudioThemeCatalog() async {
    try {
      final rows = await _supabase.from('audio_room_themes')
          .select('theme_code,theme_name,description,coin_price,sort_order')
          .eq('is_active', true)
          .order('sort_order');
      final userId = _myId;
      final owned = userId == null
          ? <dynamic>[]
          : await _supabase.from('user_audio_room_theme_inventory')
              .select('theme_code').eq('user_id', userId);
      if (!mounted) return;
      setState(() {
        _audioThemeCatalog = List<Map<String, dynamic>>.from(rows)
            .where((row) => _audioThemeImageUrls.containsKey(row['theme_code']))
            .toList();
        for (final row in owned as List) {
          _audioThemeUnlocked.add(row['theme_code'].toString());
        }
      });
    } catch (error) {      if (mounted) _showMessage('Audio themes could not load: ${_readable(error)}');
    }  }

  Future<void> _chooseAudioTheme(String code) async {
    Map<String, dynamic>? theme;
    for (final item in _audioThemeCatalog) {
      if (item['theme_code'] == code) {
        theme = item;
        break;
      }
    }
    if (theme == null) {
      _showMessage('This audio theme is not available yet.');
      return;
    }
    final selectedTheme = theme;
    final price = (selectedTheme['coin_price'] as num?)?.toInt() ?? 0;
    if (!_audioThemeUnlocked.contains(code) && price > 0) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: ZoonlTheme.surface,
          title: Text('Unlock ${selectedTheme['theme_name']}',
              style: const TextStyle(color: ZoonlTheme.champagne)),
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 28),
              const SizedBox(width: 8),
              Flexible(
                child: Text('Unlock this animated audio background for $price coins?',
                    style: const TextStyle(color: Colors.white70)),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('UNLOCK')),
          ],
        ),
      );
      if (approved != true) return;
      try {
        await _supabase.rpc('unlock_audio_room_theme',
            params: <String, dynamic>{'p_theme_code': code});
        _audioThemeUnlocked.add(code);
      } catch (error) {
        _showMessage('Theme unlock failed: ${_readable(error)}');
        return;
      }
    }

    final roomId = _roomId;
    final userId = _myId;
    if (_isLive && _isHost && roomId != null && userId != null &&
        _selectedRoomType == 'audio') {
      try {
        final updated = await _supabase.from('live_rooms')
            .update({'audio_theme_code': code})
            .eq('id', roomId)
            .eq('owner_id', userId)
            .select('id')
            .maybeSingle();
        if (updated == null) {
          _showMessage('Theme could not be applied to this room.');
          return;
        }
      } catch (error) {
        _showMessage('Theme update failed: ${_readable(error)}');
        return;
      }
    }
    if (mounted) setState(() => _audioThemeCode = code);
  }

  Future<void> _openAudioThemePicker() async {
    if (_audioThemeCatalog.isEmpty) await _loadAudioThemeCatalog();
    if (!mounted || _audioThemeCatalog.isEmpty) {
      _showMessage('Audio themes are not available right now.');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const ui.Color(0xFF79658F),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.72,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('AUDIO ROOM BACKGROUND THEMES',
                    style: TextStyle(color: ui.Color(0xFFE6C47A),
                        fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              const Text('10 FREE AUDIO ROOM THEMES',
                  style: TextStyle(color: Colors.white60, fontSize: 12)),
              const SizedBox(height: 10),
              Expanded(
                child: ListView.builder(
                  itemCount: _audioThemeCatalog.length,
                  itemBuilder: (context, index) {
                    final item = _audioThemeCatalog[index];
                    final code = item['theme_code'].toString();
                    final price = 0;
                    final owned = true;
                    final imageUrl = _audioThemeImageUrls[code];
                    return ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 54,
                          height: 54,
                          child: imageUrl == null
                              ? const ColoredBox(
                                  color: ui.Color(0xFF49305E),
                                  child: Icon(Icons.wallpaper, color: ui.Color(0xFFE6C47A)),
                                )
                              : Image.network(imageUrl, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const ColoredBox(
                                    color: ui.Color(0xFF49305E),
                                    child: Icon(Icons.wallpaper, color: ui.Color(0xFFE6C47A)),
                                  )),
                        ),
                      ),
                      title: Text(item['theme_name'].toString(),
                          style: const TextStyle(color: Colors.white)),
                      subtitle: Text(item['description'].toString(),
                          style: const TextStyle(color: Colors.white54, fontSize: 11)),
                      trailing: owned
                          ? Text(code == _audioThemeCode ? 'ACTIVE' : 'APPLY',
                              style: const TextStyle(
                                color: ui.Color(0xFF77DCCB),
                                fontWeight: FontWeight.bold,
                              ))
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 22),
                                const SizedBox(width: 4),
                                Text('$price',
                                    style: const TextStyle(
                                      color: ui.Color(0xFFE6C47A),
                                      fontWeight: FontWeight.bold,
                                    )),
                              ],
                            ),
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        await _chooseAudioTheme(code);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _starTierTitle(int star) => switch (star) {
    3 => 'Rising Star',
    4 => 'Big Star',
    5 => 'Super Star',
    _ => '$star Star',
  };

  // Star images are the owner's uploaded assets in the existing public
  // zoonl-live-cosmetics bucket. Each tier uses its own small badge and Patti.
  String _starBadgeFile(int star) => switch (star.clamp(0, 5).toInt()) {
    0 => '1796937204433.png',
    1 => '1796936987508.png',
    2 => '1796936991702.png',
    3 => '1796936999923.png',
    4 => '1796937232074.png',
    _ => '1796937003763.png',
  };

  String _starPattiFile(int star) => switch (star.clamp(1, 5).toInt()) {
    1 => '1796936898729.png',
    2 => '1796936974459.png',
    3 => '1796936979709.png',
    4 => '1796936982770.png',
    _ => '1796936970545.png',
  };

  String _starAssetUrl(String fileName) =>
      _supabase.storage.from('zoonl-live-cosmetics').getPublicUrl('Room star/$fileName');

  Future<void> _loadHostStarProgress(String userId) async {
    try {
      final utcDay = DateTime.now().toUtc().toIso8601String().substring(0, 10);
      final row = await _supabase
          .from('broadcaster_daily_stars')
          .select('total_coins,current_star')
          .eq('broadcaster_id', userId)
          .eq('day_utc', utcDay)
          .maybeSingle();
      final coins = (row?['total_coins'] as num?)?.toInt() ?? 0;
      final stars = ((row?['current_star'] as num?)?.toInt() ?? 0).clamp(0, 5).toInt();
      if (!mounted) return;
      setState(() {
        _hostStarDailyCoins = coins;
        _hostStarCount = stars;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _hostStarDailyCoins = 0;
          _hostStarCount = 0;
        });
      }
    }
  }

  Future<void> _loadHostDiamondBalance(String roomId) async {
    try {
      final value = await _supabase.rpc(
        'get_live_host_diamond_balance',
        params: <String, dynamic>{'p_room_id': roomId},
      );
      if (!mounted) return;
      setState(() => _hostDiamondBalance = (value as num?)?.toInt() ?? 0);
    } catch (_) {
      // Keep the last confirmed balance visible if a refresh is temporarily unavailable.
    }
  }

  Widget _hostStarStrip() {
    final star = _hostStarCount.clamp(0, 5).toInt();
    return InkWell(
      onTap: _showDailyStarHistory,
      borderRadius: BorderRadius.circular(30),
      child: SizedBox(
        width: 112,
        height: 58,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Image.network(
              _liveStarDisplayAssetUrl,
              width: 112,
              height: 58,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.stars_rounded, color: ui.Color(0xFFFFD66E), size: 58),
            ),
            if (star > 0)
              Container(
                width: 100,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: _starColors[star - 1].withOpacity(.72),
                      blurRadius: 13,
                      spreadRadius: 2,
                    ),
                    BoxShadow(
                      color: const ui.Color(0xFFFFE9A8).withOpacity(.42),
                      blurRadius: 5,
                      spreadRadius: 1,
                    ),
                  ],
                ),
              ),
            ColorFiltered(
              colorFilter: star > 0
                  ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
                  : const ColorFilter.matrix(<double>[
                      .2126, .7152, .0722, 0, 0,
                      .2126, .7152, .0722, 0, 0,
                      .2126, .7152, .0722, 0, 0,
                      0, 0, 0, .72, 0,
                    ]),
              child: Image.network(
                _starAssetUrl(_starPattiFile(star)),
                width: 104,
                height: 42,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Icon(
                  Icons.workspace_premium_rounded,
                  color: star > 0 ? _starColors[star - 1] : const ui.Color(0xFFB8B8C0),
                  size: 38),
              ),
            ),
            if (star > 0)
              Positioned(
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: const ui.Color(0xE91C1230),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _starColors[star - 1], width: .8),
                  ),
                  child: Text('$star STAR',
                    style: TextStyle(color: _starColors[star - 1], fontSize: 7, fontWeight: FontWeight.w900,
                      shadows: const [Shadow(color: Colors.white70, blurRadius: 4)])),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDailyStarHistory() async {
    final broadcasterId = _roomOwnerId ?? (_isHost ? _myId : null);
    if (broadcasterId == null) {
      _showMessage('Star history is not available for this room yet.');
      return;
    }
    try {
      final rows = await _supabase
          .from('daily_star_gift_records')
          .select('gift_name,sender_name,coins_spent,total_coins_after,star_after,bonus_diamonds,day_utc,created_at')
          .eq('broadcaster_id', broadcasterId)
          .order('created_at', ascending: false);
      final records = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const ui.Color(0xFFE8E8FF),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * .82,
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('DAILY STAR • PATTI HISTORY',
                    style: TextStyle(color: ui.Color(0xFF493568), fontWeight: FontWeight.w900, fontSize: 15)),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      const Text('STAR MILESTONES',
                        style: TextStyle(color: ui.Color(0xFF493568), fontWeight: FontWeight.w900, fontSize: 11)),
                      const SizedBox(height: 7),
                      for (var index = 0; index < _starThresholds.length; index++)
                        Builder(builder: (context) {
                          final milestone = _starThresholds[index];
                          final completed = _hostStarDailyCoins >= milestone;
                          final left = (milestone - _hostStarDailyCoins).clamp(0, milestone);
                          final tier = index + 1;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [ui.Color(0xFFEAF8FF), ui.Color(0xFFF6E9FF)]),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: completed ? const ui.Color(0xFFFFD66E) : Colors.white12),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 82, height: 28,
                                  child: ColorFiltered(
                                    colorFilter: completed
                                        ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
                                        : const ColorFilter.matrix(<double>[
                                            .2126,.7152,.0722,0,0,
                                            .2126,.7152,.0722,0,0,
                                            .2126,.7152,.0722,0,0,
                                            0,0,0,1,0,
                                          ]),
                                    child: Image.network(
                                      _starAssetUrl(_starPattiFile(tier)),
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('${_starTierTitle(tier)} • ${milestone.toString()} Coins',
                                        style: const TextStyle(color: ui.Color(0xFF493568), fontWeight: FontWeight.w800, fontSize: 11)),
                                      Text(completed ? 'Completed today' : '${left.toString()} coins remaining',
                                        style: const TextStyle(color: ui.Color(0xFF74658C), fontSize: 10)),
                                    ],
                                  ),
                                ),
                                if (completed)
                                  Image.network(
                                    _starAssetUrl(_starPattiFile(tier)),
                                    width: 62, height: 24, fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const Icon(Icons.workspace_premium_rounded, color: ui.Color(0xFFFFD66E)),
                                  ),
                              ],
                            ),
                          );
                        }),
                      const SizedBox(height: 12),
                      const Text('GIFT RECORDS',
                        style: TextStyle(color: ui.Color(0xFFFFD66E), fontWeight: FontWeight.w900, fontSize: 11)),
                      if (records.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(child: Text('No gifts recorded yet.', style: TextStyle(color: Colors.white70))),
                        ),
                      for (final record in records)
                        Builder(builder: (context) {
                          final date = DateTime.tryParse(record['created_at']?.toString() ?? '')?.toLocal();
                          final bonus = (record['bonus_diamonds'] as num?)?.toInt() ?? 0;
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.card_giftcard_rounded, color: ui.Color(0xFFFFD66E)),
                            title: Text('${record['gift_name']} • ${record['coins_spent']} coins',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                            subtitle: Text(
                              '${record['sender_name']} • ${date == null ? record['day_utc'] : date.toString().substring(0, 16)} • ${record['total_coins_after']} daily coins • ${record['star_after']} Star',
                              style: const TextStyle(color: Colors.white60, fontSize: 10)),
                            trailing: Text(bonus > 0 ? '+${bonus} Diamonds' : 'Logged',
                              style: const TextStyle(color: ui.Color(0xFFFFD66E), fontSize: 10, fontWeight: FontWeight.w900)),
                          );
                        }),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      _showMessage('Star history could not load: ${_readable(error)}');
    }
  }

  Future<Map<String, String>> _loadAvatarFrameUrls(List<String> userIds) async {
    if (userIds.isEmpty) return <String, String>{};
    try {
      final styles = await _supabase.from('zoonl_live_active_styles')
          .select('user_id,active_frame_code')
          .eq('project_name', 'ZOONL LIVE')
          .inFilter('user_id', userIds);
      final styleRows = List<Map<String, dynamic>>.from(
          (styles as List).map((row) => Map<String, dynamic>.from(row)));
      final codes = styleRows.map((row) => (row['active_frame_code'] ?? '').toString())
          .where((code) => code.isNotEmpty).toSet().toList();
      if (codes.isEmpty) return <String, String>{};
      final items = await _supabase.from('zoonl_live_cosmetics')
          .select('zoonl_item_code,media_url')
          .eq('item_type', 'AVATAR_FRAME')
          .inFilter('zoonl_item_code', codes);
      final urlsByCode = <String, String>{
        for (final item in items as List)
          (item['zoonl_item_code'] ?? '').toString(): (item['media_url'] ?? '').toString(),
      };
      return <String, String>{
        for (final row in styleRows)
          (row['user_id'] ?? '').toString():
              (urlsByCode[(row['active_frame_code'] ?? '').toString()] ?? ''),
      };
    } catch (_) {
      return <String, String>{};
    }
  }

  Future<void> _loadMyAvatar() async {
    final uid = _myId;
    if (uid == null) return;
    try {
      final profile = await _supabase.from('user_public_profiles')
          .select('avatar_url').eq('user_id', uid).maybeSingle();
      final frames = await _loadAvatarFrameUrls([uid]);
      if (mounted) setState(() {
        _myAvatarUrl = profile?['avatar_url']?.toString();
        _myFrameUrl = frames[uid] ?? '';
      });
    } catch (_) {}
  }

  Future<void> _loadHostIdentity(String userId) async {
    try {
      final profile = await _supabase.from('profiles')
          .select('display_name,avatar_url').eq('id', userId).maybeSingle();
      final publicProfile = await _supabase.from('user_public_profiles')
          .select('zoonl_id').eq('user_id', userId).maybeSingle();
      var hostIsOwner = false;
      try {
        hostIsOwner = await _supabase.rpc(
          'is_zoonl_owner_user',
          params: <String, dynamic>{'p_user_id': userId},
        ) == true;
      } catch (_) {
        // If the trusted role lookup is unavailable, do not show an Owner badge.
      }
      var hostOfficialRoleLabel = '';
      var hostOfficialRoleId = '';
      try {
        final rawBadges = await _supabase.rpc(
          'get_public_profile_official_badges',
          params: <String, dynamic>{'p_user_id': userId},
        );
        final badges = rawBadges is Map
            ? Map<String, dynamic>.from(rawBadges)
            : <String, dynamic>{};
        final admin = badges['admin'];
        final agency = badges['agency'];
        if (admin is Map) {
          hostOfficialRoleLabel = (admin['label'] ?? 'ZOONL LIVE • OFFICIAL ADMIN').toString();
          hostOfficialRoleId = (admin['public_id'] ?? '').toString();
        } else if (agency is Map) {
          hostOfficialRoleLabel = (agency['label'] ?? 'ZOONL LIVE • OFFICIAL AGENCY').toString();
          hostOfficialRoleId = (agency['public_id'] ?? '').toString();
        }
      } catch (_) {}
      if (hostOfficialRoleLabel.isEmpty) {
        try {
          final rawTopupBadge = await _supabase.rpc(
            'get_public_topup_agent_badge',
            params: <String, dynamic>{'p_user_id': userId},
          );
          if (rawTopupBadge is Map) {
            hostOfficialRoleLabel = (rawTopupBadge['badge_label'] ?? 'ZOONL LIVE • OFFICIAL TOP-UP AGENT').toString();
            hostOfficialRoleId = (rawTopupBadge['official_topup_id'] ?? '').toString();
          }
        } catch (_) {}
      }
      var hostAlreadyFollows = false;
      try {
        if (_myId != null && _myId != userId) {
          final followRow = await _supabase.from('user_follows')
              .select('id')
              .eq('follower_id', _myId!)
              .eq('following_id', userId)
              .maybeSingle();
          hostAlreadyFollows = followRow != null;
        }
      } catch (_) {}
      var hostFrameUrl = '';
      try {
        final activeStyle = await _supabase.from('zoonl_live_active_styles')
            .select('active_frame_code')
            .eq('user_id', userId)
            .eq('project_name', 'ZOONL LIVE')
            .maybeSingle();
        final frameCode = (activeStyle?['active_frame_code'] ?? '').toString();
        if (frameCode.isNotEmpty) {
          final frameItem = await _supabase.from('zoonl_live_cosmetics')
              .select('media_url')
              .eq('zoonl_item_code', frameCode)
              .eq('item_type', 'AVATAR_FRAME')
              .maybeSingle();
          hostFrameUrl = (frameItem?['media_url'] ?? '').toString();
        }
      } catch (_) {
        // The host identity remains available when optional frame data is unavailable.
      }
      if (!mounted) return;
      setState(() {
        _hostDisplayName = (profile?['display_name'] ?? widget.userName).toString();
        _hostAvatarUrl = profile?['avatar_url']?.toString();
        _hostZoonlId = (publicProfile?['zoonl_id'] ?? widget.userId).toString();
        _hostFrameUrl = hostFrameUrl;
        _hostIsOwner = hostIsOwner;
        _hostOfficialRoleLabel = hostOfficialRoleLabel;
        _hostOfficialRoleId = hostOfficialRoleId;
        if (hostAlreadyFollows) {
          _chatFollowing.add(userId);
        } else {
          _chatFollowing.remove(userId);
        }
      });
      unawaited(_loadHostStarProgress(userId));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hostDisplayName = widget.userName;
        _hostZoonlId = widget.userId;
        _hostFrameUrl = '';
        _hostIsOwner = false;
        _hostOfficialRoleLabel = '';
        _hostOfficialRoleId = '';
      });
    }
  }

  Widget _hostIdentityGlass() {
    final name = _hostDisplayName.isEmpty ? widget.userName : _hostDisplayName;
    final zoonlId = _hostZoonlId.isEmpty ? widget.userId : _hostZoonlId;
    final ownerId = _roomOwnerId ?? '';
    // Only render a frame when this host has explicitly equipped one.
    final identityFrameUrl = _hostFrameUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 154),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [ui.Color(0xC9B99DE8), ui.Color(0xC98D75C6), ui.Color(0xC96A9EAA)]),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: const ui.Color(0xFFFFE0A0), width: .8),
          ),
          child: Stack(
            children: [
              if (identityFrameUrl.startsWith('http'))
                Positioned.fill(
                  child: IgnorePointer(child: Transform.scale(
                    scale: 1.22,
                    child: Image.network(identityFrameUrl,
                      fit: BoxFit.fill, filterQuality: FilterQuality.high,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  )),
                ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  width: 42, height: 42,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1),
                    ),
                    child: ClipOval(
                      child: (_hostAvatarUrl ?? '').trim().isNotEmpty
                          ? Image.network(_hostAvatarUrl!, fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const ColoredBox(
                                color: ui.Color(0xFFB99AD7),
                                child: Icon(Icons.person, color: ui.Color(0xFF554478), size: 25),
                              ))
                          : const ColoredBox(
                              color: ui.Color(0xFFB7DFF4),
                              child: Icon(Icons.person, color: ui.Color(0xFF554478), size: 25),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: ui.Color(0xFF493568), fontSize: 10, fontWeight: FontWeight.w900))),
                      const SizedBox(width: 1),
                      IconButton(
                        tooltip: _chatFollowing.contains(ownerId) ? 'Following' : 'Follow streamer',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(width: 19, height: 19),
                        padding: EdgeInsets.zero,
                        onPressed: ownerId.isEmpty || _chatFollowing.contains(ownerId)
                            ? null : () => _followFromLiveChat(ownerId),
                        icon: Icon(_chatFollowing.contains(ownerId)
                            ? Icons.check_circle_rounded : Icons.add_circle_rounded,
                          color: _chatFollowing.contains(ownerId)
                              ? Colors.white54 : const ui.Color(0xFFFF405D), size: 15),
                      ),
                    ]),
                    if (_hostOfficialRoleLabel.isNotEmpty)
                      ZoonlOfficialRoleBadge(label: _hostOfficialRoleLabel, publicId: _hostOfficialRoleId),
                    if (_hostIsOwner)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                        decoration: BoxDecoration(
                          color: const ui.Color(0xFFEBD8FF),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: const ui.Color(0xFF8E63C7), width: .6),
                        ),
                        child: const Text('OFFICIAL OWNER',
                          style: TextStyle(color: ui.Color(0xFF493568), fontSize: 6, fontWeight: FontWeight.w900)),
                      ),
                    const SizedBox(height: 1),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [ui.Color(0xFFFFE7A6), ui.Color(0xFFB8792E), ui.Color(0xFF70421F)],
                        ),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: const ui.Color(0xFFFFF0C2), width: .6),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.diamonds, size: 10),
                        const SizedBox(width: 2),
                        Text(
                          'DIAMOND  $_hostDiamondBalance',
                          style: const TextStyle(color: ui.Color(0xFF271707), fontSize: 7, fontWeight: FontWeight.w900),
                        ),
                      ]),
                    ),
                  ],
                )),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadMyLevel() async {
    if (_myId == null) return;
    try {
      // Keep Live on the exact same authoritative level source as Level Screen.
      final values = await Future.wait<dynamic>([
        _supabase.rpc('zoonl_my_level'),
        _supabase.rpc('is_zoonl_owner'),
      ]);
      final level = (values[0] as num?)?.toInt() ?? 1;
      final owner = values[1] == true;
      if (!mounted) return;
      setState(() {
        _hostLevel = level.clamp(1, 100);
        _isTrustedOwner = owner;
      });
    } catch (error) {
      if (mounted) _showMessage('Live level could not load: ${_readable(error)}');
    }
  }

  Future<void> _initializePreviewCamera() async {
    if (!mounted || !_isHost || _isLive || _busy || _selectedRoomType != 'video' || _previewLoading) return;
    setState(() { _previewLoading = true; _previewError = null; });
    LocalVideoTrack? nextTrack;
    ZoonlBeautyTrackProcessor? nextProcessor;
    var sdkFilters = <Map<String, String>>[];
    var beautyReady = false;
    try {
      final permission = await Permission.camera.request();
      if (!permission.isGranted) throw StateError('Camera permission is required.');

      // Beauty is an enhancement, not a prerequisite for opening the camera.
      // If Xmagic cannot create its processing surface on this device, keep
      // the preview available through the standard LiveKit camera capture.
      try {
        nextProcessor = _createLiveBeautyProcessor();
        nextTrack = await LocalVideoTrack.createCameraTrack(CameraCaptureOptions(
          cameraPosition: _frontCamera ? CameraPosition.front : CameraPosition.back,
          maxFrameRate: 24,
          processor: nextProcessor,
        ));
        if (!nextProcessor.hasActiveProcessedTrack) {
          throw StateError(nextProcessor.diagnostic ?? 'Beauty processor did not attach.');
        }
        sdkFilters = await nextProcessor.loadAvailableFilters();
        if (sdkFilters.isEmpty) {
          throw StateError('Beauty filter catalog is unavailable.');
        }
        if (_preliveFilterEnabled && sdkFilters.any((item) => item['name'] == _previewFilter)) {
          final selectedId = sdkFilters.firstWhere((item) => item['name'] == _previewFilter)['id']!;
          await nextProcessor.update(
            look: selectedId,
            intensity: _filterStrength,
            smoothing: _beautySmoothing,
            whitening: _beautyWhitening,
            glow: _beautyGlow,
            warmth: _beautyWarmth,
            lipstick: _beautyLipstick,
            blush: _beautyBlush,
            eyeshadow: _beautyEyeshadow,
            eyeliner: _beautyEyeliner,
            eyeBrightness: _beautyEyeBrightness,
          );
        }
        beautyReady = true;
      } catch (beautyError) {
        debugPrint('ZOONL_PREVIEW_BEAUTY_FALLBACK: $beautyError');
        try { await nextTrack?.stop(); } catch (_) {}
        try { nextTrack?.dispose(); } catch (_) {}
        nextTrack = null;
        try { await nextProcessor?.dispose(); } catch (_) {}
        nextProcessor = null;
        nextTrack = await LocalVideoTrack.createCameraTrack(CameraCaptureOptions(
          cameraPosition: _frontCamera ? CameraPosition.front : CameraPosition.back,
          maxFrameRate: 24,
        ));
      }

      final filterNames = <String>[
        'Natural',
        ...sdkFilters.map((item) => item['name']!).where((name) => name.isNotEmpty),
      ];
      final filterIds = <String, String>{
        'Natural': '',
        for (final item in sdkFilters)
          if (item['name']!.isNotEmpty) item['name']!: item['id']!,
      };
      if (!mounted || _busy || _isLive || _selectedRoomType != 'video') {
        await nextTrack.stop();
        nextTrack.dispose();
        await nextProcessor?.dispose();
        return;
      }
      final oldTrack = _previewVideoTrack;
      final oldProcessor = _previewBeautyProcessor;
      _previewVideoTrack = nextTrack;
      _previewBeautyProcessor = nextProcessor;
      _previewFilters = filterNames;
      _previewFilterIdsByName = filterIds;
      if (!beautyReady || !_previewFilters.contains(_previewFilter)) {
        _previewFilter = 'Natural';
        _preliveFilterEnabled = false;
      }
      _previewError = beautyReady ? null : 'Beauty effects are temporarily unavailable. Camera preview is active.';
      nextTrack = null;
      nextProcessor = null;
      if (oldTrack != null) {
        try { await oldTrack.stop(); } catch (_) {}
        try { oldTrack.dispose(); } catch (_) {}
      }
      if (oldProcessor != null) {
        try { await oldProcessor.dispose(); } catch (_) {}
      }
      if (!beautyReady && mounted) {
        _showMessage('Camera preview is active. Beauty effects are temporarily unavailable on this device.');
      }
    } catch (error) {
      try { await nextTrack?.stop(); } catch (_) {}
      try { nextTrack?.dispose(); } catch (_) {}
      try { await nextProcessor?.dispose(); } catch (_) {}
      if (mounted) _previewError = error.toString();
    } finally {
      if (mounted) setState(() => _previewLoading = false);
    }
  }

  Future<void> _disposePreviewCamera({bool keepProcessor = false}) async {
    final oldTrack = _previewVideoTrack;
    final oldProcessor = _previewBeautyProcessor;
    _previewVideoTrack = null;
    _previewBeautyProcessor = null;
    if (keepProcessor && oldProcessor != null) {
      final previous = _liveBeautyProcessor;
      _liveBeautyProcessor = oldProcessor;
      if (previous != null && !identical(previous, oldProcessor)) {
        try { await previous.dispose(); } catch (_) {}
      }
    }
    if (oldTrack != null) {
      try { await oldTrack.stop(); } catch (_) {}
      try { oldTrack.dispose(); } catch (_) {}
    }
    if (oldProcessor != null && !keepProcessor) {
      try { await oldProcessor.dispose(); } catch (_) {}
    }
  }

  Future<void> _flipPreviewCamera() async {
    final track = _previewVideoTrack;
    if (track == null) {
      _showMessage('Camera preview is not ready yet.');
      return;
    }
    try {
      final nextPosition = _frontCamera ? CameraPosition.back : CameraPosition.front;
      await track.setCameraPosition(nextPosition);
      if (mounted) {
        setState(() {
          _frontCamera = !_frontCamera;
          _frontLiveCamera = _frontCamera;
        });
      }
    } catch (error) {
      _showMessage('Camera switch failed: ' + _readable(error));
    }
  }

  ColorFilter get _selectedPreviewColorFilter {
    const identity = <double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ];
    if (!_preliveFilterEnabled) return const ColorFilter.matrix(identity);
    final strength = _filterStrength.clamp(0.0, 1.0);
    // Pre-live preview color controls mirror the color settings sent to
    // the native face-aware LiveKit processor. Face smoothing itself is
    // performed on the outgoing native video frames.
    final presets = <String, ({double saturation, double contrast, double brightness, double red, double green, double blue})>{
      'Soft Glow': (saturation: .92, contrast: .96, brightness: 9, red: 3, green: 2, blue: 0),
      'Vivid': (saturation: 1.34, contrast: 1.12, brightness: 1, red: 0, green: 0, blue: 0),
      'Cinema': (saturation: .86, contrast: 1.20, brightness: -5, red: 3, green: 1, blue: 7),      'Warm': (saturation: 1.08, contrast: 1.05, brightness: 3, red: 8, green: 2, blue: -8),      'Sunset': (saturation: 1.18, contrast: 1.10, brightness: 2, red: 12, green: 0, blue: -10),
      'Cool': (saturation: 1.04, contrast: 1.06, brightness: 2, red: -5, green: 1, blue: 9),
      'Ice': (saturation: .92, contrast: 1.12, brightness: 7, red: -5, green: 2, blue: 12),
      'Rose': (saturation: 1.12, contrast: 1.04, brightness: 3, red: 9, green: -3, blue: 3),
      'Peach': (saturation: 1.05, contrast: 1.02, brightness: 7, red: 10, green: 3, blue: -4),
      'Mint': (saturation: 1.08, contrast: 1.06, brightness: 3, red: -4, green: 8, blue: 3),
      'Lavender': (saturation: .98, contrast: 1.08, brightness: 4, red: 5, green: 0, blue: 10),
      'Mono': (saturation: 0, contrast: 1.08, brightness: 0, red: 0, green: 0, blue: 0),
    };
    final preset = presets[_previewFilter] ??
        (saturation: 1.0, contrast: 1.0, brightness: 0.0,
         red: 0.0, green: 0.0, blue: 0.0);

    const lr = .2126;
    const lg = .7152;
    const lb = .0722;
    final sat = preset.saturation;
    final contrast = 1 + (preset.contrast - 1) * strength;
    final saturation = 1 + (sat - 1) * strength;
    final beautyGlow = _beautyGlow.clamp(0.0, 1.0) * strength * 5.0;
    final beautyWarmth = _beautyWarmth.clamp(-1.0, 1.0) * strength * 18.0;
    final red = (preset.red * strength) + 128 * (1 - contrast) +
        preset.brightness * strength + beautyGlow + beautyWarmth;
    final green = (preset.green * strength) + 128 * (1 - contrast) +
        preset.brightness * strength + beautyGlow;
    final blue = (preset.blue * strength) + 128 * (1 - contrast) +
        preset.brightness * strength + beautyGlow - beautyWarmth;
    final matrix = <double>[
      (lr * (1 - saturation) + saturation) * contrast,
      (lg * (1 - saturation)) * contrast,
      (lb * (1 - saturation)) * contrast, 0,
      red + preset.brightness * strength,
      (lr * (1 - saturation)) * contrast,
      (lg * (1 - saturation) + saturation) * contrast,
      (lb * (1 - saturation)) * contrast, 0,
      green + preset.brightness * strength,
      (lr * (1 - saturation)) * contrast,
      (lg * (1 - saturation)) * contrast,
      (lb * (1 - saturation) + saturation) * contrast, 0,
      blue + preset.brightness * strength,
      0, 0, 0, 1, 0,
    ];
    return ColorFilter.matrix(matrix);
  }

  Future<void> _loadLastRoomPoster() async {
    final userId = _myId;
    if (userId == null || _roomPosterFile != null || (_roomPosterUrl ?? '').isNotEmpty) return;
    try {
      final rows = await _supabase
          .from('live_rooms')
          .select('poster_url')
          .eq('owner_id', userId)
          .not('poster_url', 'is', null)
          .order('created_at', ascending: false)
          .limit(1);
      if (!mounted || rows.isEmpty) return;
      final savedUrl = rows.first['poster_url']?.toString() ?? '';
      if (savedUrl.isNotEmpty) setState(() => _roomPosterUrl = savedUrl);
    } catch (error) {
      debugPrint('Last room poster could not be restored: $error');
    }
  }

  Future<void> _pickRoomPoster() async {
    if (_busy || _posterUploading) return;
    try {
      final picked = await _roomPosterPicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 88,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _roomPosterFile = picked;
        _roomPosterUrl = null;
      });
    } catch (error) {
      _showMessage('Poster select नहीं हुआ: ' + error.toString());
    }
  }

  Future<String?> _uploadRoomPoster(String userId) async {
    final file = _roomPosterFile;
    if (file == null) return _roomPosterUrl;
    setState(() => _posterUploading = true);
    try {
      final extension = file.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
      final path = userId + '/' + DateTime.now().microsecondsSinceEpoch.toString() + '.' + extension;
      await _supabase.storage.from('live-room-posters').upload(
        path,
        File(file.path),
        fileOptions: FileOptions(contentType: extension == 'png' ? 'image/png' : 'image/jpeg', upsert: false),
      );
      final url = _supabase.storage.from('live-room-posters').getPublicUrl(path);
      if (mounted) {
        setState(() {
          _roomPosterUrl = url;
          _roomPosterFile = null;
        });
      } else {
        _roomPosterUrl = url;
        _roomPosterFile = null;
      }
      return url;
    } finally {
      if (mounted) setState(() => _posterUploading = false);
    }
  }

  // ---------- Host: go live ----------
  Future<void> _startLive() async {
    if (_busy) return;

    final myId = _myId;
    final title = _titleController.text.trim();

    if (myId == null) {
      _showMessage('Live शुरू करने के लिए पहले Login करें।');
      return;
    }

    if (title.isEmpty) {
      _showMessage('Please enter a live room title.');
      return;
    }
    if (_roomPosterFile == null && (_roomPosterUrl ?? '').isEmpty) {
      _showMessage('GO LIVE से पहले Live Room Poster चुनें।');
      return;
    }
    if (_selectedRoomType == 'video' && _previewVideoTrack == null) {
      _showMessage('पहले Camera Preview तैयार होने दें।');
      return;
    }
    if ((_privateRoom || _lockedRoom) && !_canUsePrivateRooms) {
      _showMessage('Private and locked rooms unlock at Level 10.');
      return;
    }

    final requestedPermissions = <Permission>[Permission.microphone];
    if (_selectedRoomType == 'video') requestedPermissions.add(Permission.camera);
    if (!mounted) return;
    setState(() => _busy = true);
    Map<Permission, PermissionStatus> permissions;
    try {
      permissions = await requestedPermissions.request();
    } catch (error) {
      if (mounted) setState(() => _busy = false);
      _showMessage('Camera/Microphone permission check failed: ${_readable(error)}');
      return;
    }
    if (permissions[Permission.microphone]?.isGranted != true ||
        (_selectedRoomType == 'video' && permissions[Permission.camera]?.isGranted != true)) {
      if (mounted) setState(() => _busy = false);
      _showMessage('इस Room के लिए जरूरी Microphone/Camera permission दें।');
      return;
    }

    if (!mounted) return;
    try {
      String? posterUrl = _roomPosterUrl;
      if (_roomPosterFile != null) {
        posterUrl = await _uploadRoomPoster(myId);
      }
      if (_selectedRoomType == 'video') {
        // Carry the exact preview lens into the LiveKit capture session.
        _frontLiveCamera = _frontCamera;
        await _disposePreviewCamera(keepProcessor: true);
      }
      // Close any old room of mine that is stuck as live.
      await _supabase
          .from('live_rooms')
          .update({'is_live': false})
          .eq('owner_id', myId)
          .eq('is_live', true);

      final row = await _supabase
          .from('live_rooms')
          .insert({
            'owner_id': myId,
            'room_name': title,
            'room_type': _selectedRoomType,
            'audio_seat_capacity': 8,
            'audio_partner_seats_enabled': false,
            'is_private': _privateRoom,
            'is_locked': _lockedRoom || _privateRoom,
            'is_live': true,
            'poster_url': posterUrl,
            'video_filter_code': _selectedRoomType == 'video' && _preliveFilterEnabled ? _previewFilter : 'Natural',
            'video_filter_strength': _selectedRoomType == 'video' && _preliveFilterEnabled ? _filterStrength : 0.0,
            'audio_theme_code': _selectedRoomType == 'audio' ? _audioThemeCode : 'aurora',
          })
          .select('id')
          .single();

      final roomId = row['id'] as String;
      _roomId = roomId;
      _roomOwnerId = myId;
      unawaited(_loadChatModerationAccess());
      unawaited(_loadHostIdentity(myId));
      unawaited(_loadHostDiamondBalance(roomId));
      final liveLevel = await _supabase.rpc('zoonl_my_level');
      _hostLevel = ((liveLevel as num?)?.toInt() ?? 1).clamp(1, 100);
      unawaited(_loadHostStarProgress(myId));

      await _connectLiveKit(roomId);
      _startLiveSessionHeartbeat(roomId);
      _subscribeRealtime(roomId);
      // The host's own equipped Entry effect must fire when their broadcast starts.
      unawaited(
        _supabase.rpc(
          'zoonl_emit_room_entry',
          params: <String, dynamic>{'p_room_id': roomId},
        ).then((_) {}).catchError((_) {}),
      );

      if (!mounted) return;
      setState(() {
        _roomName = title;
        _isLive = true;
        _messages.clear();
        _seenMessageIds.clear();
      });

      _showMessage('आप Live हैं।');
      unawaited(_checkPendingPkInvitations());
    } catch (error) {
      // Preserve the selected cover if LiveKit connection fails, so retry does not require reselecting it.
      final roomId = _roomId;
      _roomId = null;
      if (roomId != null) await _markRoomEnded(roomId);
      await _closeChannel();
      await _disconnectLiveKit();
      _showMessage('Live शुरू नहीं हुआ: ${_readable(error)}');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (!_isLive && _selectedRoomType == 'video') {
          unawaited(_initializePreviewCamera());
        }
      }
    }
  }

  // ---------- Viewer: join ----------
  Future<void> _joinAsViewer() async {
    final roomId = widget.joinRoomId!;
    var joined = false;

    try {
      if (_myId == null) {
        _showMessage('Live देखने के लिए पहले Login करें।');
        return;
      }

      final room = await _supabase
          .from('live_rooms')
          .select('room_name, owner_id, is_live, room_type, is_private, is_locked, video_filter_code, video_filter_strength, audio_theme_code, poster_url, audio_seat_capacity, audio_partner_seats_enabled, room_music_playlist, room_music_index, room_music_playing, room_music_position_ms, room_music_started_at')
          .eq('id', roomId)
          .maybeSingle();

      if (room == null || room['is_live'] != true) {
        _showMessage('यह Live खत्म हो चुका है।');
        return;
      }
      // live_rooms.is_live is the authoritative public room state. A delayed
      // session heartbeat during network handover must not eject a valid viewer.
      // Session rows are diagnostic only and are checked without blocking entry.
      try {
        await _supabase
            .from('room_live_sessions')
            .select('id')
            .eq('room_id', roomId)
            .eq('session_status', 'live')
            .limit(1);
      } catch (_) {
        // A temporary session-table/network failure must not prevent joining
        // a room that is still marked live.
      }

      _roomOwnerId = room['owner_id'] as String?;
      if (_roomOwnerId != null) unawaited(_loadHostIdentity(_roomOwnerId!));
      _roomName = (room['room_name'] ?? '').toString();
      _selectedRoomType = (room['room_type'] ?? 'video').toString().toLowerCase();
      _audioThemeCode = (room['audio_theme_code'] ?? 'aurora').toString();
      _audioSeatCapacity = (room['audio_seat_capacity'] as num?)?.toInt() ?? 8;
      _audioPartnerSeatsEnabled = room['audio_partner_seats_enabled'] == true;
      if (_selectedRoomType == 'audio') unawaited(_applyRoomMusicState(room));
      _privateRoom = room['is_private'] == true;
      _lockedRoom = room['is_locked'] == true;
      _previewFilter = _previewFilters.contains(room['video_filter_code']?.toString())
          ? room['video_filter_code'].toString()
          : 'Natural';
       _preliveFilterEnabled = _previewFilter != 'Natural' &&
           ((room['video_filter_strength'] as num?)?.toDouble() ?? 0.0) > 0;
       _roomPosterUrl = room['poster_url']?.toString();
      _filterStrength = ((room['video_filter_strength'] as num?)?.toDouble() ?? 0.35)
          .clamp(0.0, 1.0).toDouble();
      _filterConfirmed = true;
      final dynamic hostLevel = await _supabase.rpc(
        'zoonl_level_for_user',
        params: <String, dynamic>{'p_user_id': _roomOwnerId},
      );
      _hostLevel = (hostLevel as num?)?.toInt().clamp(1, 100) ?? 1;

      await _connectLiveKit(roomId);
      _subscribeRealtime(roomId);

      if (!mounted) return;
      setState(() {
        _roomId = roomId;
        _isLive = true;
      });
      unawaited(_loadHostDiamondBalance(roomId));
      unawaited(_loadChatModerationAccess());
      joined = true;
      // Enter the real Live Room first, then place the active PK overlay above it.
      // This keeps the room's own chat, gifts, profile and controls underneath.
      final initialPkBattleId = widget.initialPkBattleId;
      if (initialPkBattleId != null && !_initialPkOpened) {
        _initialPkOpened = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _isLive) {
            unawaited(_pushPkBattle(initialBattleId: initialPkBattleId, mode: PkMode.friend));
          }
        });
      }
      // Announce this authenticated viewer using their server-owned equipped entry.
      unawaited(_supabase.rpc('zoonl_emit_room_entry', params: <String, dynamic>{'p_room_id': roomId})
          .then((_) {}).catchError((_) {}));
    } catch (error) {
      _showMessage('Live में जुड़ नहीं सके: ${_readable(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
      if (!joined) {
        await _closeChannel();
        await _disconnectLiveKit();
        if (mounted) Navigator.of(context).maybePop();
      }
    }
  }

  ZoonlBeautyTrackProcessor? get _activeBeautyProcessor =>
      _isLive ? _liveBeautyProcessor : _previewBeautyProcessor;

  ZoonlBeautyTrackProcessor _createLiveBeautyProcessor() {
    final look = _preliveFilterEnabled ? _previewFilter : 'Natural';
    final strength = _preliveFilterEnabled ? _filterStrength : 0.0;
    return ZoonlBeautyTrackProcessor(
      look: look == 'Natural' ? 'natural' : (_previewFilterIdsByName[look] ?? ''),
      intensity: strength,
      smoothing: _beautySmoothing,
      whitening: _beautyWhitening,
      glow: _beautyGlow,
      warmth: _beautyWarmth,
      lipstick: _beautyLipstick,
      blush: _beautyBlush,
      eyeshadow: _beautyEyeshadow,
      eyeliner: _beautyEyeliner,
      eyeBrightness: _beautyEyeBrightness,
    );
  }

  Future<void> _updateLiveBeautyProcessor({
    required String look,
    required double strength,
  }) async {
    final processor = _activeBeautyProcessor;
    if (processor == null) return;
    await processor.update(
      look: look == 'Natural' ? 'natural' : (_previewFilterIdsByName[look] ?? ''),
      intensity: strength,
      smoothing: _beautySmoothing,
      whitening: _beautyWhitening,
      glow: _beautyGlow,
      warmth: _beautyWarmth,
      lipstick: _beautyLipstick,
      blush: _beautyBlush,
      eyeshadow: _beautyEyeshadow,
      eyeliner: _beautyEyeliner,
      eyeBrightness: _beautyEyeBrightness,
    );
    if (processor.diagnostic != null) {
      _showMessage('Beauty update failed: ${processor.diagnostic}');
    }
  }

Future<void> _disconnectLiveKit() async {
    _liveKitReconnectTimer?.cancel();
    _liveKitReconnectTimer = null;
    final room = _lk;
    _lk = null;
    final events = _lkEvents;
    _lkEvents = null;
    if (room != null) {
      room.removeListener(_onRoomChanged);
      if (events != null) {
        try { await events.dispose(); } catch (_) {}
      }
      try { await room.disconnect(); } catch (_) {}
      try { await room.dispose(); } catch (_) {}
    } else if (events != null) {
      try { await events.dispose(); } catch (_) {}
    }
    final processor = _liveBeautyProcessor;
    _liveBeautyProcessor = null;
    if (processor != null) {
      try { await processor.dispose(); } catch (_) {}
    }
  }
  VideoTrack? _activeVideoTrack() {
    final room = _lk;
    if (room == null) return null;

    if (_isHost) {
      final pubs = room.localParticipant?.videoTrackPublications;
      if (pubs != null) {
        for (final pub in pubs) {
          final track = pub.track;
          if (track != null) return track;
        }
      }
    } else {
      final remote = room.remoteParticipants.values.toList();
      if (_roomOwnerId != null) {
        final host = remote.where((p) => p.identity == _roomOwnerId);
        for (final participant in host) {
          for (final pub in participant.videoTrackPublications) {
            final track = pub.track;
            if (pub.subscribed && track is VideoTrack) return track;
          }
        }
      }
      for (final participant in remote) {
        for (final pub in participant.videoTrackPublications) {
          final track = pub.track;
          if (pub.subscribed && track is VideoTrack) return track;
        }
      }
    }
    return null;
  }

  // ---------- LiveKit (video + audio) ----------
  Future<void> _connectLiveKit(String roomId) async {
    final response = await _supabase.functions.invoke(
      'livekit-token',
      body: {'room_id': roomId},
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    final url = (data['url'] ?? '').toString().trim();
    final token = (data['token'] ?? '').toString().trim();
    if (url.isEmpty || token.isEmpty) {
      throw StateError('Live connection token is incomplete. Please retry.');
    }

    final room = Room();
    _lk = room;
    room.addListener(_onRoomChanged);
    final events = room.createListener();
    _lkEvents = events;
    events
      ..on<RoomReconnectingEvent>((_) {
        if (!mounted || !identical(_lk, room)) return;
        setState(() => _liveKitReconnecting = true);
        debugPrint('ZOONL_LIVEKIT: media reconnecting for $roomId');
      })
      ..on<RoomAttemptReconnectEvent>((event) {
        if (!mounted || !identical(_lk, room)) return;
        setState(() => _liveKitReconnecting = true);
        debugPrint('ZOONL_LIVEKIT: reconnect attempt ${event.attempt}/${event.maxAttemptsRetry}');
      })
      ..on<RoomReconnectedEvent>((_) {
        if (!mounted || !identical(_lk, room)) return;
        _liveKitReconnectTimer?.cancel();
        _liveKitReconnectTimer = null;
        _liveKitReconnectAttempts = 0;
        setState(() => _liveKitReconnecting = false);
        unawaited(_refreshLiveAuthoritativeState(roomId));
      })
      ..on<RoomDisconnectedEvent>((event) {
        if (!mounted || !identical(_lk, room) || !_isLive) return;
        debugPrint('ZOONL_LIVEKIT: unexpected disconnect: $event');
        setState(() => _liveKitReconnecting = true);
        _scheduleLiveKitRecovery(roomId);
      });

    await room.connect(
      url,
      token,
      roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
    );

    _isGuest = data['is_guest'] == true;
    _guestSeatId = data['seat_id']?.toString();
    if (_isGuest) unawaited(_loadMyAvatar());
    _guestAudioAllowed = _isHost || data['can_use_audio'] == true;
    _microphoneEnabled = data['audio_enabled'] == true;
    _guestVideoAllowed = _selectedRoomType == 'video' &&
        (_isHost || data['video_enabled'] == true);
    if (_isHost || _isGuest) {
      if (_isGuest && _guestAudioAllowed) {
        final micPermission = await Permission.microphone.request();
        if (!micPermission.isGranted) {
          throw StateError('Microphone permission is required for guest audio.');
        }
      }
      if (_isGuest && _guestVideoAllowed) {
        final cameraPermission = await Permission.camera.request();
        _guestVideoAllowed = cameraPermission.isGranted;
      }
      await room.localParticipant?.setMicrophoneEnabled(
        _guestAudioAllowed && _microphoneEnabled,
      );
      if (_selectedRoomType == 'video') {
        await _setLiveCameraSafely(
          room,
          enabled: _guestVideoAllowed && _cameraEnabled,
        );
      }
    }
    _liveKitReconnectAttempts = 0;
    if (mounted) setState(() => _liveKitReconnecting = false);
  }

  void _scheduleLiveKitRecovery(String roomId) {
    if (!mounted || !_isLive || _roomId != roomId ||
        _liveKitReconnectTimer?.isActive == true) return;
    _liveKitReconnectTimer = Timer(const Duration(seconds: 2), () {
      _liveKitReconnectTimer = null;
      unawaited(_recoverLiveKit(roomId));
    });
  }

  Future<void> _recoverLiveKit(String roomId) async {
    if (!mounted || !_isLive || _roomId != roomId || _liveKitReconnectInFlight) return;
    _liveKitReconnectInFlight = true;
    _liveKitReconnectAttempts++;
    final attempt = _liveKitReconnectAttempts;
    try {
      await _disconnectLiveKit();
      if (!mounted || !_isLive || _roomId != roomId) return;
      if (mounted) setState(() => _liveKitReconnecting = true);
      final retryExponent = (attempt - 1).clamp(0, 4).toInt();
      final delaySeconds = (2 << retryExponent).clamp(2, 30).toInt();
      await Future<void>.delayed(Duration(seconds: delaySeconds));
      if (!mounted || !_isLive || _roomId != roomId) return;
      await _connectLiveKit(roomId);
      if (mounted) {
        setState(() => _liveKitReconnecting = false);
        _showMessage('Live connection restored.');
      }
      unawaited(_refreshLiveAuthoritativeState(roomId));
    } catch (error) {
      debugPrint('ZOONL_LIVEKIT_RECOVERY: attempt $attempt failed: $error');
      await _disconnectLiveKit();
      if (mounted && _isLive && _roomId == roomId) {
        setState(() => _liveKitReconnecting = true);
        _liveKitReconnectTimer = Timer(
          Duration(seconds: (2 << _liveKitReconnectAttempts.clamp(0, 4).toInt()).clamp(2, 30).toInt()),
          () {
            _liveKitReconnectTimer = null;
            unawaited(_recoverLiveKit(roomId));
          },
        );
      }
    } finally {
      _liveKitReconnectInFlight = false;
    }
  }
  Future<void> _setLiveCameraSafely(
    Room room, {
    required bool enabled,
  }) async {
    final participant = room.localParticipant;
    if (participant == null) {
      if (enabled) throw StateError('Live camera participant is not ready.');
      return;
    }
    if (!enabled) {
      await participant.setCameraEnabled(false);
      return;
    }

    ZoonlBeautyTrackProcessor? processor;
    try {
      processor = _liveBeautyProcessor ?? _createLiveBeautyProcessor();
      await participant.setCameraEnabled(
        true,
        cameraCaptureOptions: CameraCaptureOptions(
          cameraPosition: _frontLiveCamera ? CameraPosition.front : CameraPosition.back,
          maxFrameRate: 24,
          processor: processor,
        ),
      );
      if (!processor.hasActiveProcessedTrack) {
        throw StateError(processor.diagnostic ?? 'Beauty processor did not attach to the Live camera.');
      }
      _liveBeautyProcessor = processor;
    } catch (beautyError) {
      debugPrint('ZOONL_LIVE_BEAUTY_FALLBACK: $beautyError');
      try { await participant.setCameraEnabled(false); } catch (_) {}
      if (processor != null) {
        try { await processor.dispose(); } catch (_) {}
      }
      if (identical(_liveBeautyProcessor, processor)) _liveBeautyProcessor = null;

      // Never let an optional beauty SDK failure prevent a standard camera
      // track from being published to the live room.
      await participant.setCameraEnabled(
        true,
        cameraCaptureOptions: CameraCaptureOptions(
          cameraPosition: _frontLiveCamera ? CameraPosition.front : CameraPosition.back,
          maxFrameRate: 24,
        ),
      );
      if (mounted) {
        _showMessage('Camera is active. Beauty effects are temporarily unavailable.');
      }
    }
  }

  Future<void> _refreshViewerPreview() async {
    final room = _lk;
    if (room == null || _loadingViewerPreview) return;
    final ids = room.remoteParticipants.values.where((p) => _isHost || p.identity != _roomOwnerId)
      .map((p) => p.identity).where((id) => id.isNotEmpty).take(40).toList();
    if (ids.isEmpty) { if (mounted && _viewerPreviewProfiles.isNotEmpty) setState(() => _viewerPreviewProfiles = []); return; }
    _loadingViewerPreview = true;
    try {
      final rows = await _supabase.from('profiles').select('id,display_name,avatar_url').inFilter('id', ids);
      final byId = <String, Map<String, dynamic>>{for (final row in rows) row['id'].toString(): Map<String, dynamic>.from(row)};
      final next = ids.map((id) => byId[id] ?? <String, dynamic>{'id':id,'display_name':'Viewer','avatar_url':null}).toList();
      if (mounted) setState(() => _viewerPreviewProfiles = next);
    } catch (_) {
      if (mounted) setState(() => _viewerPreviewProfiles = ids.map((id) => <String,dynamic>{'id':id,'display_name':'Viewer'}).toList());
    } finally { _loadingViewerPreview = false; }
  }

  Widget _viewerPreviewStrip(int viewers) {
    final audioSeats = _guestSeats.where((seat) =>
      (seat['seat_status'] == 'occupied' || seat['seat_status'] == 'muted') &&
      seat['user_id'] != null).toList()
      ..sort((a,b) => ((a['seat_number'] as num?)?.toInt() ?? 0)
          .compareTo((b['seat_number'] as num?)?.toInt() ?? 0));
    final preview = _selectedRoomType == 'audio'
        ? audioSeats.take(4).toList()
        : _viewerPreviewProfiles.take(4).toList();
    return Material(color: Colors.transparent, child: InkWell(
      onTap: _showLiveViewerList,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: const ui.Color(0xAA050505),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const ui.Color(0x77FFFFFF))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.visibility, color: Colors.white, size: 15),
          const SizedBox(width: 5),
          Text('$viewers', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
          if (_selectedRoomType == 'audio') ...[
            const SizedBox(width: 5),
            Text('${audioSeats.length} SEATED', style: const TextStyle(
              color: ui.Color(0xFFFFE0A0), fontSize: 8, fontWeight: FontWeight.w900)),
            const SizedBox(width: 4),
            ...preview.map((p) {
              final url = (p['avatar_url'] ?? '').toString();
              final id = (p['zoonl_id'] ?? '').toString();
              return Padding(padding: const EdgeInsets.only(left: 3),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 25, height: 25,
                    decoration: BoxDecoration(shape: BoxShape.circle,
                      border: Border.all(color: const ui.Color(0xFFE6C47A))),
                    child: ClipOval(child: url.startsWith('http')
                      ? Image.network(url, fit: BoxFit.cover,
                          errorBuilder: (_,__,___) => const Icon(Icons.person, color: Colors.white70, size: 15))
                      : const ColoredBox(color: ui.Color(0xFF29243A),
                          child: Icon(Icons.person, color: Colors.white70, size: 15)))),
                  if (id.isNotEmpty) Text(id, style: const TextStyle(
                    color: Colors.white, fontSize: 6, fontWeight: FontWeight.w700)),
                ]));
            }),
            if (audioSeats.length > 4) Text('+ ${audioSeats.length - 4}',
              style: const TextStyle(color: Colors.white70, fontSize: 8)),
          ] else ...[
            const SizedBox(width: 5),
            ...preview.map((p) {
              final url = (p['avatar_url'] ?? '').toString();
              return Container(width:29,height:29,margin:const EdgeInsets.only(right:3),
                decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:const ui.Color(0xFFE6C47A))),
                child:ClipOval(child:url.isEmpty
                  ? const ColoredBox(color:ui.Color(0xFF29243A),child:Icon(Icons.person,color:Colors.white70,size:17))
                  : Image.network(url,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Icon(Icons.person,color:Colors.white70,size:17))));
            }),
            if (viewers > 4) const Text('+', style: TextStyle(color: Colors.white70, fontSize: 9)),
          ],
          const Icon(Icons.chevron_right, color: Colors.white70, size: 15),
        ]),
      ),
    ));
  }

  void _onRoomChanged() {
    if (!mounted) return;

    // LiveKit participants can briefly disappear during network handover.
    // A participant-list change is not proof that the broadcaster ended the room.
    setState(() {});
    unawaited(_refreshViewerPreview());
  }

  Future<void> _showLiveViewerList() async {
    final room = _lk;
    if (!mounted) return;
    final participants = room == null ? [] : room.remoteParticipants.values.where((p) =>
      _isHost || p.identity != _roomOwnerId).toList();
    final ids = participants.map((p) => p.identity).where((id) => id.isNotEmpty).toList();
    final activeRoomId = _roomId;
    var tab = 0;
    var periodKey = 'daily';
    var rankingLoading = false;
    var rankingRows = <Map<String, dynamic>>[];
    String? rankingError;
    final viewerRows = <Map<String, dynamic>>[];
    try {
      if (ids.isNotEmpty) {
        final rows = await _supabase.from('user_public_profiles')
            .select('user_id,display_name,username,avatar_url,zoonl_id').inFilter('user_id', ids);
        viewerRows.addAll(List<Map<String, dynamic>>.from((rows as List).map((e) => Map<String, dynamic>.from(e as Map))));
      }
    } catch (_) {}
    Future<void> loadRanking(void Function(void Function()) update) async {
      if (activeRoomId == null) return;
      update(() { rankingLoading = true; rankingError = null; });
      try {
        final rows = await _supabase.rpc('room_top_gifters', params: <String, dynamic>{
          'p_room_id': activeRoomId,
          'p_period': periodKey,
        });
        final next = List<Map<String, dynamic>>.from(
          (rows as List).map((row) => Map<String, dynamic>.from(row as Map)));
        update(() { rankingRows = next; rankingLoading = false; });
      } catch (error) {
        update(() { rankingError = _readable(error); rankingLoading = false; });
      }
    }
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true,
      backgroundColor: const ui.Color(0xFFE7E8FF),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) => StatefulBuilder(builder: (context, setSheetState) {
        return SafeArea(child: SizedBox(height: MediaQuery.of(context).size.height * .72,
          child: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(16,14,16,10), child: Row(children: [
              Expanded(child: Text(tab == 0 ? 'LIVE VIEWERS • ${ids.length}' : (_selectedRoomType == 'audio' ? 'TOP ROOM GIFTERS' : 'TOP LIVE SENDERS'),
                style: const TextStyle(color: ui.Color(0xFF493568),fontSize:15,fontWeight:FontWeight.w900))),
              IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close,color:ui.Color(0xFF493568))),
            ])),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
              Expanded(child: _control(icon: Icons.visibility_rounded,label:'Viewers',onTap:()=>setSheetState(()=>tab=0))),
              const SizedBox(width: 8),
              Expanded(child: _control(icon: Icons.leaderboard_rounded,label:_selectedRoomType == 'audio' ? 'Top Gifters' : 'History',onTap:(){
                setSheetState(()=>tab=1);
                if (rankingRows.isEmpty && !rankingLoading) unawaited(loadRanking(setSheetState));
              })),
            ])),
            if (tab == 1) Padding(padding: const EdgeInsets.fromLTRB(8,8,8,4), child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value:'daily',label:Text('Daily')),
                ButtonSegment(value:'weekly',label:Text('Weekly')),
                ButtonSegment(value:'monthly',label:Text('Monthly')),
                ButtonSegment(value:'all_time',label:Text('History')),
              ],
              selected: <String>{periodKey},
              onSelectionChanged: (values) {
                periodKey=values.first;
                rankingRows=[];
                unawaited(loadRanking(setSheetState));
              },
            )),
            const Divider(color: ui.Color(0x55493568),height:1),
            Expanded(child: tab == 0
              ? (viewerRows.isEmpty
                ? const Center(child: Text('No viewers currently visible.',style:TextStyle(color:ui.Color(0xFF493568))))
                : ListView.builder(itemCount: viewerRows.length,itemBuilder:(_,i){
                    final p=viewerRows[i]; final avatar=(p['avatar_url']??'').toString();
                    return ListTile(dense:true,
                      leading:CircleAvatar(backgroundImage:avatar.startsWith('http')?NetworkImage(avatar):null,
                        child:avatar.startsWith('http')?null:const Icon(Icons.person)),
                      title:Text((p['display_name']??p['username']??'Viewer').toString(),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700)),
                      subtitle:Text('ZOONL ID: ${p['zoonl_id']??'Not set'}',style:const TextStyle(color:Colors.white60,fontSize:10)),
                    );
                  }))
              : rankingLoading
                ? const Center(child:ZoonlBrandLoader())
                : rankingError != null
                  ? Center(child:Text(rankingError!,style:const TextStyle(color:Colors.redAccent)))
                  : rankingRows.isEmpty
                    ? const Center(child:Text('No gifts sent in this period yet.',style:TextStyle(color:Colors.white60)))
                    : ListView.separated(itemCount:rankingRows.length,separatorBuilder:(_,__)=>const Divider(color:ui.Color(0x22FFFFFF),height:1),
                      itemBuilder:(_,i){
                        final p=rankingRows[i]; final avatar=(p['avatar_url']??'').toString();
                        return ListTile(dense:true,
                          leading:Row(mainAxisSize:MainAxisSize.min,children:[
                            SizedBox(width:22,child:Text('#${p['rank']}',style:const TextStyle(color:ui.Color(0xFFFFD36A),fontWeight:FontWeight.w900))),
                            CircleAvatar(backgroundImage:avatar.startsWith('http')?NetworkImage(avatar):null,
                              child:avatar.startsWith('http')?null:const Icon(Icons.person)),
                          ]),
                          title:Text((p['display_name']??p['username']??'Sender').toString(),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800)),
                          subtitle:Text('ZOONL ID: ${p['zoonl_id']??'Not set'}',style:const TextStyle(color:Colors.white54,fontSize:9)),
                          trailing:Text((p['total_coins'] ?? 0).toString(),style:const TextStyle(color:ui.Color(0xFFFFD36A),fontSize:13,fontWeight:FontWeight.w900)),
                        );
                      })),
          ]),
        ));
      }),
    );
  }


  Future<void> _applyRoomMusicState(Map<String, dynamic> row) async {
    if (_selectedRoomType != 'audio') return;
    final raw = row['room_music_playlist'];
    final playlist = raw is List
        ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    final index = ((row['room_music_index'] as num?)?.toInt() ?? 0)
        .clamp(0, playlist.isEmpty ? 0 : playlist.length - 1);
    final playing = row['room_music_playing'] == true;
    final positionMs = (row['room_music_position_ms'] as num?)?.toInt() ?? 0;
    final startedAt = DateTime.tryParse((row['room_music_started_at'] ?? '').toString());
    var targetPosition = positionMs;
    if (playing && startedAt != null) {
      targetPosition += DateTime.now().toUtc().difference(startedAt.toUtc()).inMilliseconds.clamp(0, 86400000);
    }
    if (mounted) {
      setState(() {
        _roomMusicPlaylist = playlist;
        _roomMusicIndex = index;
        _roomMusicPlaying = playing;
      });
    } else {
      _roomMusicPlaylist = playlist;
      _roomMusicIndex = index;
      _roomMusicPlaying = playing;
    }
    if (playlist.isEmpty || index >= playlist.length) {
      _roomMusicCurrentUrl = null;
      try { await _roomMusicPlayer?.stop(); } catch (_) {}
      return;
    }
    final url = (playlist[index]['url'] ?? '').toString();
    if (url.isEmpty) return;
    final player = _roomMusicPlayer ??= AudioPlayer();
    if (_isHost && !_roomMusicListenerAttached) {
      _roomMusicListenerAttached = true;
      player.processingStateStream.listen((state) {
        if (state == ProcessingState.completed && _isHost && _roomMusicPlaying && !_roomMusicAutoAdvanceBusy && _roomMusicPlaylist.length > 1) {
          _roomMusicAutoAdvanceBusy = true;
          unawaited(_setRoomMusicPlayback(index: (_roomMusicIndex + 1) % _roomMusicPlaylist.length, playing: true)
            .whenComplete(() => _roomMusicAutoAdvanceBusy = false));
        }
      });
    }
    try {
      if (_roomMusicCurrentUrl != url) {
        await player.setUrl(url);
        _roomMusicCurrentUrl = url;
      }
      await player.setVolume(_roomMusicVolume);
      final duration = player.duration;
      final safePosition = duration == null
          ? Duration(milliseconds: targetPosition)
          : Duration(milliseconds: targetPosition).compareTo(duration) > 0
              ? duration
              : Duration(milliseconds: targetPosition);
      await player.seek(safePosition);
      if (playing) {
        if (!player.playing) unawaited(player.play());
      } else if (player.playing) {
        await player.pause();
      }
    } catch (error) {
      if (mounted) _showMessage('Room music could not start: ${_readable(error)}');
    }
  }

  Future<void> _chooseRoomMusicFiles() async {
    if (!_isHost || _roomId == null || _myId == null || _roomMusicBusy) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.audio, allowMultiple: true, withData: false,
    );
    if (picked == null || picked.files.isEmpty) return;
    setState(() => _roomMusicBusy = true);
    try {
      final playlist = List<Map<String, dynamic>>.from(_roomMusicPlaylist);
      for (final item in picked.files) {
        final path = item.path;
        if (path == null || path.isEmpty) continue;
        final file = File(path);
        final ext = item.extension?.toLowerCase() ?? 'mp3';
        final safeName = item.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final objectPath = '${_myId}/${_roomId}/${DateTime.now().microsecondsSinceEpoch}_$safeName';
        final mime = switch (ext) {
          'm4a' => 'audio/mp4',
          'aac' => 'audio/aac',
          'wav' => 'audio/wav',
          'ogg' => 'audio/ogg',
          _ => 'audio/mpeg',
        };
        await _supabase.storage.from('zoonl-room-music').upload(
          objectPath, file, fileOptions: FileOptions(contentType: mime, upsert: true),
        );
        playlist.add(<String, dynamic>{
          'name': item.name,
          'url': _supabase.storage.from('zoonl-room-music').getPublicUrl(objectPath),
        });
      }
      if (playlist.isEmpty) throw Exception('No readable audio files were selected.');
      await _supabase.from('live_rooms').update({
        'room_music_playlist': playlist,
        'room_music_index': 0,
        'room_music_playing': true,
        'room_music_position_ms': 0,
        'room_music_started_at': DateTime.now().toUtc().toIso8601String(),
        'room_music_updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', _roomId!).eq('owner_id', _myId!);
      await _applyRoomMusicState({
        'room_music_playlist': playlist, 'room_music_index': 0,
        'room_music_playing': true, 'room_music_position_ms': 0,
        'room_music_started_at': DateTime.now().toUtc().toIso8601String(),
      });
      if (mounted) _showMessage('Room playlist updated. Everyone in this room will hear it.');
    } catch (error) {
      if (mounted) _showMessage('Music upload failed: ${_readable(error)}');
    } finally {
      if (mounted) setState(() => _roomMusicBusy = false);
    }
  }

  Future<void> _setRoomMusicPlayback({bool? playing, int? index}) async {
    if (!_isHost || _roomId == null || _myId == null || _roomMusicPlaylist.isEmpty) return;
    final nextIndex = (index ?? _roomMusicIndex).clamp(0, _roomMusicPlaylist.length - 1);
    final nextPlaying = playing ?? _roomMusicPlaying;
    final currentPosition = _roomMusicPlayer?.position.inMilliseconds ?? 0;
    final now = DateTime.now().toUtc();
    final startedAt = nextPlaying ? now.subtract(Duration(milliseconds: index == null ? currentPosition : 0)) : null;
    try {
      final patch = <String, dynamic>{
        'room_music_index': nextIndex,
        'room_music_playing': nextPlaying,
        'room_music_position_ms': nextPlaying ? (index == null ? currentPosition : 0) : currentPosition,
        'room_music_started_at': startedAt?.toIso8601String(),
        'room_music_updated_at': now.toIso8601String(),
      };
      await _supabase.from('live_rooms').update(patch).eq('id', _roomId!).eq('owner_id', _myId!);
      await _applyRoomMusicState({
        'room_music_playlist': _roomMusicPlaylist,
        ...patch,
      });
    } catch (error) {
      if (mounted) _showMessage('Music control failed: ${_readable(error)}');
    }
  }

  Future<void> _openRoomMusicPanel() async {
    if (_roomMusicPlaylist.isEmpty && !_isHost) {
      _showMessage('The host has not started room music yet.');
      return;
    }
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true,
      backgroundColor: const ui.Color(0xFF5A4779),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) => StatefulBuilder(builder: (context, setSheetState) {
        final current = _roomMusicPlaylist.isEmpty ? 'No track selected' :
          (_roomMusicPlaylist[_roomMusicIndex]['name'] ?? 'Room music').toString();
        return SafeArea(child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('ROOM MUSIC', style: TextStyle(color: ui.Color(0xFFFFE7B0), fontSize: 15, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text(current, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(onPressed: _roomMusicPlaylist.isEmpty ? null : () async {
                await _setRoomMusicPlayback(index: (_roomMusicIndex - 1).clamp(0, _roomMusicPlaylist.length - 1));
                setSheetState(() {});
              }, icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 30)),
              IconButton(onPressed: _roomMusicPlaylist.isEmpty ? null : () async {
                await _setRoomMusicPlayback(playing: !_roomMusicPlaying);
                setSheetState(() {});
              }, icon: Icon(_roomMusicPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                color: const ui.Color(0xFFFFE0A0), size: 44)),
              IconButton(onPressed: _roomMusicPlaylist.isEmpty ? null : () async {
                final next = (_roomMusicIndex + 1) % _roomMusicPlaylist.length;
                await _setRoomMusicPlayback(index: next, playing: true);
                setSheetState(() {});
              }, icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 30)),
            ]),
            Row(children: [
              const Icon(Icons.volume_down_rounded, color: Colors.white70),
              Expanded(child: Slider(
                value: _roomMusicVolume, min: 0, max: 1,
                onChanged: (value) async {
                  _roomMusicVolume = value;
                  await _roomMusicPlayer?.setVolume(value);
                  setSheetState(() {});
                },
              )),
              const Icon(Icons.volume_up_rounded, color: Colors.white70),
            ]),
            if (_isHost) ...[
              const Divider(color: Colors.white24),
              SizedBox(width: double.infinity, child: OutlinedButton.icon(
                onPressed: _roomMusicBusy ? null : () async {
                  Navigator.pop(sheetContext);
                  await _chooseRoomMusicFiles();
                },
                icon: _roomMusicBusy
                  ? const SizedBox(width: 16, height: 16, child: ZoonlBrandLoader(strokeWidth: 2))
                  : const Icon(Icons.library_music_rounded),
                label: Text(_roomMusicBusy ? 'UPLOADING TRACKS' : 'ADD MUSIC FROM PHONE'),
              )),
              if (_roomMusicPlaylist.isNotEmpty)
                Text('${_roomMusicPlaylist.length} tracks in the shared room playlist',
                  style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ],
            const SizedBox(height: 4),
            const Text('Playback is synchronized for everyone in this room. Volume is local to each listener.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 10)),
          ]),
        ));
      }),
    );
  }

  Future<void> _setGuestCallOpen(bool open) async {
    final roomId = _roomId, myId = _myId;
    if (!_isHost || roomId == null || myId == null) return;
    try {
      await _supabase.from('live_rooms').update({'guest_call_open': open}).eq('id', roomId).eq('owner_id', myId);
      if (mounted) setState(() => _guestCallOpen = open);
      await _refreshGuestState();
    } catch (error) { _showMessage('Call setting failed: ${_readable(error)}'); }
  }

  Future<void> _respondToCallRequest(Map<String, dynamic> request, bool accept) async {
    try {
      await _supabase.rpc('room_respond_guest_call', params: <String, dynamic>{'p_request_id':request['id'],'p_accept':accept});
      await _refreshGuestState();
      _showMessage(accept ? 'Call request accepted.' : 'Call request declined.');
    } catch (error) { _showMessage('Call request failed: ${_readable(error)}'); }
  }

  Future<void> _showCallFriendPicker() async {
    final roomId = _roomId, uid = _myId;
    if (!_isHost || roomId == null || uid == null) return;
    try {
      final edges = await _supabase.from('friendships').select('user_one,user_two').or('user_one.eq.$uid,user_two.eq.$uid');
      final ids = <String>{};
      for (final edge in edges as List) {
        final row = Map<String,dynamic>.from(edge);
        final other = row['user_one']?.toString()==uid ? row['user_two']?.toString() : row['user_one']?.toString();
        if (other != null && other.isNotEmpty) ids.add(other);
      }
      if (ids.isEmpty) { _showMessage('Your ZOONL Friend list is empty.'); return; }
      final rows = await _supabase.from('user_public_profiles').select('user_id,display_name,username,avatar_url,zoonl_id').inFilter('user_id',ids.toList()).order('display_name');
      final friends = List<Map<String,dynamic>>.from((rows as List).map((e)=>Map<String,dynamic>.from(e as Map)));
      if (!mounted) return;
      await showModalBottomSheet<void>(context:context,isScrollControlled:true,backgroundColor:const ui.Color(0xFF241832),
        shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(22))),
        builder:(sheetContext)=>SafeArea(child:SizedBox(height:math.min(MediaQuery.of(sheetContext).size.height*.58,430),
          child:Column(children:[
            const Padding(padding:EdgeInsets.all(14),child:Text('INVITE ZOONL FRIEND TO CALL',style:TextStyle(color:ui.Color(0xFFFFE0A0),fontWeight:FontWeight.w900))),
            Expanded(child:ListView.builder(itemCount:friends.length,itemBuilder:(_,i){
              final friend=friends[i]; final avatar=(friend['avatar_url']??'').toString();
              return ListTile(dense:true,leading:CircleAvatar(backgroundImage:avatar.startsWith('http')?NetworkImage(avatar):null,child:avatar.startsWith('http')?null:const Icon(Icons.person)),
                title:Text((friend['display_name']??friend['username']??'Friend').toString(),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800)),
                subtitle:Text('ZOONL ID: ${friend['zoonl_id']??'Not set'}',style:const TextStyle(color:Colors.white60,fontSize:10)),
                trailing:const Icon(Icons.video_call_rounded,color:ui.Color(0xFFFFD36A)),
                onTap:() async {
                  final target=(friend['zoonl_id']??'').toString();
                  if(target.isEmpty){_showMessage('This friend has no ZOONL ID.');return;}
                  final used=_guestSeats.where((s)=>s['seat_status']=='occupied'||s['seat_status']=='muted').map((s)=>(s['seat_number'] as num?)?.toInt()??0).toSet();
                  final max=_selectedRoomType=='video'?4:_audioSeatCapacity;
                  final seat=List<int>.generate(max,(n)=>n+1).firstWhere((n)=>!used.contains(n),orElse:()=>0);
                  if(seat==0){_showMessage('All call seats are full.');return;}
                  try{
                    await _supabase.rpc('room_invite_guest',params:<String,dynamic>{'p_room_id':roomId,'p_target_zoonl_id':target,'p_seat_number':seat,'p_video_enabled':_selectedRoomType=='video','p_audio_enabled':true});
                    if(sheetContext.mounted)Navigator.pop(sheetContext);
                    _showMessage('Call invitation sent.');
                  }catch(error){_showMessage('Call invite failed: ${_readable(error)}');}
                });
            })),
          ]))));
    } catch(error) { _showMessage('Friend list failed: ${_readable(error)}'); }
  }

  Future<void> _openCallControlPanel() async {
    await _refreshGuestState();
    if (!mounted) return;
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,backgroundColor:const ui.Color(0xFF241832),
      shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(22))),
      builder:(sheetContext)=>StatefulBuilder(builder:(context,setSheetState)=>SafeArea(child:Padding(
        padding:const EdgeInsets.fromLTRB(14,12,14,16),
        child:SizedBox(height:math.min(MediaQuery.of(context).size.height*.62,470),
          child:Column(children:[
            Container(width:40,height:4,decoration:BoxDecoration(color:Colors.white38,borderRadius:BorderRadius.circular(5))),
            const SizedBox(height:12),
            Row(children:[
              const Expanded(child:Text('LIVE CALL',style:TextStyle(color:ui.Color(0xFFFFE0A0),fontWeight:FontWeight.w900,fontSize:15))),
              if(_isHost) Switch.adaptive(value:_guestCallOpen,onChanged:(v)async{await _setGuestCallOpen(v);if(sheetContext.mounted)setSheetState((){});}),
              Text(_guestCallOpen?'OPEN':'CLOSED',style:const TextStyle(color:Colors.white70,fontSize:10,fontWeight:FontWeight.w800)),
            ]),
            if(_isHost)...[
              Align(alignment:Alignment.centerLeft,child:Text('JOIN REQUESTS • ${_pendingCallRequests.length}',style:const TextStyle(color:ui.Color(0xFFFFE0A0),fontSize:10,fontWeight:FontWeight.w900))),
              const SizedBox(height:6),
              Expanded(child:_pendingCallRequests.isEmpty
                ? const Center(child:Text('No call requests yet.',style:TextStyle(color:Colors.white60)))
                : ListView.builder(itemCount:_pendingCallRequests.length,itemBuilder:(_,i){
                    final req=_pendingCallRequests[i]; final avatar=(req['avatar_url']??'').toString();
                    return ListTile(dense:true,
                      leading:CircleAvatar(backgroundImage:avatar.startsWith('http')?NetworkImage(avatar):null,child:avatar.startsWith('http')?null:const Icon(Icons.person)),
                      title:Text((req['display_name']??req['username']??'Viewer').toString(),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800)),
                      subtitle:Text(_selectedRoomType == 'audio' ? 'Waiting for host acceptance • Next available seat' : 'Call request • Seat ${req['seat_number']}',style:const TextStyle(color:Colors.white60,fontSize:10)),
                      trailing:Wrap(children:[
                        IconButton(onPressed:()async{await _respondToCallRequest(req,false);if(sheetContext.mounted)setSheetState((){});},icon:const Icon(Icons.close,color:Colors.redAccent)),
                        IconButton(onPressed:()async{await _respondToCallRequest(req,true);if(sheetContext.mounted)setSheetState((){});},icon:const Icon(Icons.check_circle,color:ui.Color(0xFF62E6B5))),
                      ]));
                  })),
              SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:(){Navigator.pop(sheetContext);_showCallFriendPicker();},icon:const Icon(Icons.person_add_alt_1),label:const Text('INVITE ZOONL FRIEND'))),
            ] else ...[
              const Spacer(),
              Text(_guestCallOpen?'Host is accepting call requests.':'Host has closed call requests.',style:const TextStyle(color:Colors.white70)),
              const SizedBox(height:12),
              SizedBox(width:double.infinity,child:FilledButton.icon(
                onPressed:!_guestCallOpen||_isGuest?null:(){Navigator.pop(sheetContext);_requestLiveCall();},
                icon:const Icon(Icons.video_call_rounded),label:const Text('REQUEST TO JOIN CALL'))),
              const Spacer(),
            ],
          ]),
        ),
      ))),
    );
  }

  Future<void> _checkOutgoingPkInvite() async {
    final battleId = _outgoingPkBattleId;
    if (battleId == null || _openingOutgoingPk || !mounted) return;
    try {
      final rows = await _supabase.from('pk_participants').select('user_id')
          .eq('battle_id', battleId);
      if ((rows as List).length >= 2 && mounted && _outgoingPkBattleId == battleId) {
        _openingOutgoingPk = true;
        _outgoingPkBattleId = null;
        await _pushPkBattle(initialBattleId: battleId, mode: PkMode.friend);
      }
    } catch (_) {
    } finally {
      _openingOutgoingPk = false;
    }
  }

  Future<void> _refreshGuestState() async {
    final roomId = _roomId;
    final myId = _myId;
    if (!mounted || !_isLive || roomId == null || myId == null || _guestRefreshInFlight) return;
    _guestRefreshInFlight = true;
    unawaited(_checkOutgoingPkInvite());

    try {
      final roomState = await _supabase.from('live_rooms').select('guest_call_open').eq('id', roomId).maybeSingle();
      final isCallOpen = roomState?['guest_call_open'] == true;
      if (mounted && _guestCallOpen != isCallOpen) setState(() => _guestCallOpen = isCallOpen);
      if (_isHost) {
        final pendingRows = await _supabase.from('room_guest_call_requests')
            .select('id, requester_id, seat_number, created_at')
            .eq('room_id', roomId).eq('host_id', myId).eq('request_status', 'pending')
            .gt('expires_at', DateTime.now().toUtc().toIso8601String())
            .order('created_at', ascending: true).limit(30);
        final pending = List<Map<String, dynamic>>.from((pendingRows as List).map((e) => Map<String, dynamic>.from(e as Map)));
        final ids = pending.map((e) => e['requester_id'].toString()).toSet().toList();
        if (ids.isNotEmpty) {
          final profiles = await _supabase.from('user_public_profiles')
              .select('user_id,display_name,username,avatar_url,zoonl_id').inFilter('user_id', ids);
          final byId = <String, Map<String, dynamic>>{for (final p in profiles as List) p['user_id'].toString(): Map<String, dynamic>.from(p as Map)};
          for (final request in pending) { request.addAll(byId[request['requester_id'].toString()] ?? <String, dynamic>{}); }
        }
        if (mounted) setState(() => _pendingCallRequests = pending);
      }
      if (_selectedRoomType == 'audio') {
        final snapshot = await _supabase.rpc(
          'room_audio_seat_snapshot',
          params: <String, dynamic>{'p_room_id': roomId},
        );
        final rows = (snapshot as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList();
        _syncSeatEmojiPlayback(rows);
        if (mounted) {
          setState(() => _guestSeats = rows);
        }
        if (!_isHost) {
          final mySeat = rows.where((seat) =>
              seat['user_id']?.toString() == myId &&
              (seat['seat_status'] == 'occupied' || seat['seat_status'] == 'muted')).toList();
          if (mySeat.isNotEmpty) _missingOwnSeatSnapshots = 0;
          if (mySeat.isNotEmpty &&
               (mySeat.first['is_host_muted'] == true || mySeat.first['is_audio_enabled'] == false) &&
               _microphoneEnabled) {
            try {
              await _lk?.localParticipant?.setMicrophoneEnabled(false);
              if (mounted) setState(() => _microphoneEnabled = false);
            } catch (_) {}
          }
          if (mySeat.isNotEmpty && mounted && !_audioSeatConnecting) {
            final id = mySeat.first['id']?.toString();
            if ((!_isGuest || _lk == null) && !_liveKitReconnectInFlight) {
              _audioSeatConnecting = true;
              try {
                // Do not tear down a working room when the seat row changes.
                if (_lk != null) await _disconnectLiveKit();
                await _connectLiveKit(roomId);
                if (mounted) {
                  setState(() {
                    _isGuest = true;
                    _guestSeatId = id;
                  });
                }
              } finally {
                _audioSeatConnecting = false;
              }
            } else if (_guestSeatId != id && mounted) {
              setState(() => _guestSeatId = id);
            }
          } else if (mySeat.isEmpty && _isGuest && !_leavingGuest) {
            _missingOwnSeatSnapshots++;
            // Ignore one transient/incomplete snapshot; only release after
            // repeated authoritative snapshots confirm the seat is gone.
            if (_missingOwnSeatSnapshots >= 3) {
              await _disconnectLiveKit();
              if (mounted) {
                setState(() {
                  _isGuest = false;
                  _guestSeatId = null;
                  _missingOwnSeatSnapshots = 0;
                });
                _showMessage('The host removed you from the Audio Room seat.');
              }
            }
          }
        }
      } else if (_isHost) {
        final rows = await _supabase
            .from('room_guest_seats')
            .select('id, seat_number, user_id, seat_status, is_video_enabled, is_audio_enabled, is_host_muted')
            .eq('room_id', roomId)
            .order('seat_number', ascending: true);
        final seats = (rows as List)
            .map((row) => Map<String, dynamic>.from(row as Map)).toList();
        final guestIds = seats.where((seat) =>
            seat['user_id'] != null &&
            (seat['seat_status'] == 'occupied' || seat['seat_status'] == 'muted'))
            .map((seat) => seat['user_id'].toString()).toSet().toList();
        if (guestIds.isNotEmpty) {
          final profiles = await _supabase.from('user_public_profiles')
              .select('user_id,display_name,username,avatar_url,zoonl_id')
              .inFilter('user_id', guestIds);
          final byId = <String, Map<String, dynamic>>{
            for (final row in profiles as List)
              row['user_id'].toString(): Map<String, dynamic>.from(row as Map),
          };
          final framesByUser = await _loadAvatarFrameUrls(guestIds);
          for (final seat in seats) {
            final seatUserId = seat['user_id']?.toString() ?? '';
            final profile = byId[seatUserId];
            if (profile != null) seat.addAll(profile);
            seat['frame_url'] = framesByUser[seatUserId] ?? '';
          }
        }
        if (mounted) {
          setState(() => _guestSeats = seats);
        }
        return;
      }

      if (!_isHost) {
        final invitations = await _supabase
            .from('room_guest_invitations')
            .select('id, seat_number, inviter_id, invite_status, expires_at, is_video_enabled, is_audio_enabled')
            .eq('room_id', roomId)
            .eq('invitee_id', myId)
            .eq('invite_status', 'pending')
            .gt('expires_at', DateTime.now().toUtc().toIso8601String())
            .order('created_at', ascending: false)
            .limit(1);
        if ((invitations as List).isNotEmpty && !_guestInviteDialogShown) {
          unawaited(_showIncomingGuestInvite(
            Map<String, dynamic>.from(invitations.first as Map),
          ));
        }
        if (_selectedRoomType == 'video') {
          final seat = await _supabase
              .from('room_guest_seats')
              .select('id, seat_number, is_video_enabled, is_audio_enabled')
              .eq('room_id', roomId)
              .eq('user_id', myId)
              .inFilter('seat_status', ['occupied', 'muted'])
              .maybeSingle();
          if (seat != null && !_isGuest && !_audioSeatConnecting && !_liveKitReconnectInFlight) {
            _audioSeatConnecting = true;
            try {
              await _disconnectLiveKit();
              await _connectLiveKit(roomId);
              if (mounted) setState(() {
                _isGuest = true;
                _guestSeatId = seat['id']?.toString();
              });
            } finally {
              _audioSeatConnecting = false;
            }
          } else if (mounted && seat != null) {
            setState(() => _guestSeatId = seat['id']?.toString());
          }
        } else if (_isGuest) {
          final seat = await _supabase
              .from('room_guest_seats')
              .select('id, seat_number, is_video_enabled, is_audio_enabled')
              .eq('room_id', roomId)
              .eq('user_id', myId)
              .inFilter('seat_status', ['occupied', 'muted'])
              .maybeSingle();
          if (mounted && seat != null) {
            setState(() => _guestSeatId = seat['id']?.toString());
          }
        }
      }
    } catch (error) {
      // Polling is best-effort; a failed snapshot must not evict a seated guest.
    } finally {
      _guestRefreshInFlight = false;
    }
  }

  void _syncSeatEmojiPlayback(List<Map<String, dynamic>> rows) {
    final presentSeats = <int>{};
    for (final seat in rows) {
      final seatNumber = (seat['seat_number'] as num?)?.toInt();
      if (seatNumber == null) continue;
      presentSeats.add(seatNumber);
      final emojiId = int.tryParse(seat['seat_emoji_id']?.toString() ?? '');
      final updatedAt = seat['seat_emoji_updated_at']?.toString() ?? '';
      if (emojiId == null) {
        _lastSeatEmojiIds.remove(seatNumber);
        _lastSeatEmojiUpdatedAt.remove(seatNumber);
        _activeSeatEmojiIds.remove(seatNumber);
        _seatEmojiTimers.remove(seatNumber)?.cancel();
      } else {
        final previousUpdatedAt = _lastSeatEmojiUpdatedAt[seatNumber];
        final sameEmojiRepeated = _lastSeatEmojiIds[seatNumber] == emojiId &&
            previousUpdatedAt != null &&
            updatedAt.isNotEmpty &&
            previousUpdatedAt != updatedAt;
        if (_lastSeatEmojiIds[seatNumber] != emojiId || sameEmojiRepeated) {
          _startSeatEmojiPlayback(seatNumber, emojiId);
        }
        if (updatedAt.isNotEmpty) {
          _lastSeatEmojiUpdatedAt[seatNumber] = updatedAt;
        }
      }
    }
    for (final seatNumber in _lastSeatEmojiIds.keys.toList()) {
      if (!presentSeats.contains(seatNumber)) {
        _lastSeatEmojiIds.remove(seatNumber);
        _lastSeatEmojiUpdatedAt.remove(seatNumber);
        _activeSeatEmojiIds.remove(seatNumber);
        _seatEmojiTimers.remove(seatNumber)?.cancel();
      }
    }
  }

  void _startSeatEmojiPlayback(int seatNumber, int emojiId) {
    _lastSeatEmojiIds[seatNumber] = emojiId;
    _activeSeatEmojiIds[seatNumber] = emojiId;
    _seatEmojiTimers.remove(seatNumber)?.cancel();
    if (mounted) setState(() {});
    _seatEmojiTimers[seatNumber] = Timer(const Duration(milliseconds: 5500), () {
      if (!mounted || _activeSeatEmojiIds[seatNumber] != emojiId) return;
      setState(() => _activeSeatEmojiIds.remove(seatNumber));
      _seatEmojiTimers.remove(seatNumber);
    });
  }

  Future<void> _loadSeatEmojis() async {
    if (_seatEmojiLoading || _seatEmojis.isNotEmpty) return;
    _seatEmojiLoading = true;
    try {
      final rows = await _supabase.from('seat_emojis')
          .select('id, display_name, storage_path, required_tier')
          .eq('is_active', true)
          .order('id');
      if (!mounted) return;
      setState(() {
        _seatEmojis = List<Map<String, dynamic>>.from(rows);
      });
    } catch (_) {
      if (mounted) _showMessage('Seat Emojis could not be loaded.');
    } finally {
      _seatEmojiLoading = false;
    }
  }

  String _seatEmojiUrl(Map<String, dynamic> emoji) {
    final path = emoji['storage_path']?.toString() ?? '';
    return _supabase.storage.from('zoonl-live-cosmetics').getPublicUrl(path);
  }

  Future<void> _showPendingSeatCall(Map<String, dynamic> request) async {
    if (!mounted || _callRequestDialogShown) return;
    _callRequestDialogShown = true;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const ui.Color(0xFF49345F),
        title: const Text('Guest seat request',
            style: TextStyle(color: ui.Color(0xFFFFE0A0))),
        content: Text(
          'A viewer wants to join audio seat ${request['seat_number']}.',
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('REJECT'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ACCEPT'),
          ),
        ],
      ),
    );
    try {
      final seatId = await _supabase.rpc('room_respond_guest_call',
          params: <String, dynamic>{
            'p_request_id': request['id'],
            'p_accept': accepted == true,
          });
      if (accepted == true && seatId != null) {
        await _refreshGuestState();
      }
    } catch (error) {
      _showMessage('Seat request could not be processed: ${_readable(error)}');
    } finally {
      _callRequestDialogShown = false;
    }
  }

  Future<void> _showHostSeatOptions(Map<String, dynamic> seat) async {
    if (!_isHost) return;
    final number = (seat['seat_number'] as num?)?.toInt() ?? 1;
    if (number == 1) return;
    final occupied = seat['seat_status'] == 'occupied' || seat['seat_status'] == 'muted';
    final enabled = seat['is_enabled'] == true;
    final locked = seat['is_locked'] == true;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const ui.Color(0xFF302044),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('SEAT $number CONTROL',
            style: const TextStyle(color: ui.Color(0xFFFFE0A0), fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          if (occupied)
            const Text('This seat is occupied. Remove the guest first to change its lock.',
              style: TextStyle(color: Colors.white70), textAlign: TextAlign.center)
          else ...[
            ListTile(
              leading: Icon(locked ? Icons.lock_open_rounded : Icons.lock_rounded,
                color: const ui.Color(0xFFFFE0A0)),
              title: Text(locked ? 'Unlock seat' : 'Lock seat',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              onTap: () async {
                Navigator.pop(sheetContext);
                await _setAudioSeat(number, locked: !locked);
              },
            ),
            ListTile(
              leading: Icon(enabled ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                color: const ui.Color(0xFF8CEBFF)),
              title: Text(enabled ? 'Disable seat' : 'Enable seat',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              onTap: () async {
                Navigator.pop(sheetContext);
                await _setAudioSeat(number, enabled: !enabled);
              },
            ),
            if (!locked && enabled)
              ListTile(
                leading: const Icon(Icons.event_seat_rounded, color: ui.Color(0xFF8CEBFF)),
                title: const Text('Move host to this seat',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _moveHostToAudioSeat(number);
                },
              ),
          ],
        ]),
      )),
    );
  }

  Future<void> _setAudioSeat(int seatNumber, {bool? enabled, bool? locked}) async {
    final roomId = _roomId;
    if (!_isHost || roomId == null || seatNumber == 1) return;
    final matches = _guestSeats.where((row) =>
        (row['seat_number'] as num?)?.toInt() == seatNumber).toList();
    final seat = matches.isEmpty ? null : matches.first;
    if (seat == null || seat['seat_status'] == 'occupied') {
      _showMessage('An occupied seat cannot be changed.');
      return;
    }
    try {
      await _supabase.rpc('room_host_set_audio_seat', params: <String, dynamic>{
        'p_room_id': roomId,
        'p_seat_number': seatNumber,
        'p_enabled': enabled ?? (seat['is_enabled'] != true),
        'p_locked': locked ?? (seat['is_locked'] == true),
      });
      await _refreshGuestState();
    } catch (error) {
      _showMessage('Seat setting failed: ${_readable(error)}');
    }
  }

  Future<void> _moveGuestToAudioSeat(int seatNumber) async {
    final roomId = _roomId;
    if (roomId == null || !_isGuest || _isHost || _guestCallOpen) return;
    final targets = _guestSeats.where((seat) =>
      (seat['seat_number'] as num?)?.toInt() == seatNumber &&
      seat['seat_status'] == 'available' &&
      seat['is_enabled'] == true && seat['is_locked'] != true).toList();
    if (targets.isEmpty || seatNumber == 1) {
      _showMessage('That seat is not available.');
      return;
    }
    try {
      final moved = await _supabase.rpc('room_move_guest_seat',
        params: <String, dynamic>{'p_room_id': roomId, 'p_seat_number': seatNumber});
      if (moved == null) throw StateError('Seat change was not completed.');
      if (mounted) setState(() => _guestSeatId = moved.toString());
      await _refreshGuestState();
      _showMessage('You moved to Seat $seatNumber.');
    } catch (error) {
      _showMessage('Could not change seat: ${_readable(error)}');
    }
  }

  Future<void> _openSeatEmojiPicker(int seatNumber) async {
    final roomId = _roomId;
    final userId = _myId;
    if (roomId == null || userId == null) return;
    await _loadSeatEmojis();
    if (!mounted) return;
    final ownSeat = _guestSeats.where((row) =>
        row['user_id']?.toString() == userId &&
        (row['seat_number'] as num?)?.toInt() == seatNumber).isNotEmpty;
    if (!ownSeat) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const ui.Color(0xFF49345F),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .62,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('SEAT EMOJIS',
                        style: TextStyle(color: Colors.white,
                            fontSize: 15, fontWeight: FontWeight.w900,
                            letterSpacing: .8)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const ui.Color(0xFF6D28D9),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const ui.Color(0xFFFFC94A)),
                    ),
                    child: Text('${_seatEmojis.length} • 3D',
                        style: const TextStyle(color: Colors.white,
                            fontSize: 10, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
            Expanded(child: GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4, mainAxisSpacing: 10, crossAxisSpacing: 10),
              itemCount: _seatEmojis.length,
              itemBuilder: (context, index) {
                final emoji = _seatEmojis[index];
                final tier = (emoji['required_tier'] ?? 'FREE').toString().toUpperCase();
                return InkWell(
                  onTap: () async {
                    try {
                      await _supabase.rpc('room_set_seat_emoji',
                          params: <String, dynamic>{
                            'p_room_id': roomId,
                            'p_seat_number': seatNumber,
                            'p_emoji_id': emoji['id'],
                          });
                      _startSeatEmojiPlayback(
                        seatNumber,
                        (emoji['id'] as num).toInt(),
                      );
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                      await _refreshGuestState();
                    } catch (error) {
                      _showMessage('Emoji is not available for your membership: ${_readable(error)}');
                    }
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [ui.Color(0xFF263243), ui.Color(0xFF111923)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: tier == 'VVIP'
                            ? const ui.Color(0xFFFFD36A)
                            : tier == 'SVIP'
                                ? const ui.Color(0xFFC39BFF)
                                : tier == 'VIP'
                                    ? const ui.Color(0xFF63C9FF)
                                    : const ui.Color(0x667F91A8),
                        width: 1.2,
                      ),
                      boxShadow: const [
                        BoxShadow(color: ui.Color(0x44000000), blurRadius: 8,
                            offset: Offset(0, 3)),
                      ],
                    ),
                    padding: const EdgeInsets.all(6),
                    child: Column(children: [
                      Expanded(child: Image.network(_seatEmojiUrl(emoji),
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                              Icons.emoji_emotions, color: Colors.white, size: 30))),
                      Text(emoji['display_name'].toString(),
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 8)),
                      if (tier != 'FREE') Text(tier,
                          style: const TextStyle(color: ui.Color(0xFFFFE0A0),
                              fontSize: 7, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                );
              },
            )),
          ]),
        ),
      ),
    );
  }

  Future<void> _subscribePkInvitations() async {
    final uid = _myId;
    if (uid == null || !_isHost || _selectedRoomType != 'video') return;
    try {
      final pending = await _supabase.from('pk_invitations')
          .select('id,battle_id,inviter_id,created_at')
          .eq('invited_user_id', uid).eq('invitation_status', 'pending')
          .order('created_at', ascending: false).limit(1);
      if (pending.isNotEmpty && mounted) {
        unawaited(_showIncomingPkInvitation(Map<String, dynamic>.from(pending.first)));
      }
    } catch (_) {}
    final channel = _supabase.channel('pk_invites_live_$uid').onPostgresChanges(
      event: PostgresChangeEvent.insert, schema: 'public', table: 'pk_invitations',
      filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'invited_user_id', value: uid),
      callback: (payload) => unawaited(_showIncomingPkInvitation(Map<String, dynamic>.from(payload.newRecord))),
    );
    _pkInviteChannel = channel;
    await channel.subscribe();
  }

  Future<void> _checkPendingPkInvitations() async {
    final uid = _myId;
    if (uid == null || !_isHost || !_isLive || _selectedRoomType != 'video') return;
    try {
      final pending = await _supabase.from('pk_invitations')
          .select('id,battle_id,inviter_id,created_at')
          .eq('invited_user_id', uid).eq('invitation_status', 'pending')
          .gte('created_at', DateTime.now().toUtc().subtract(const Duration(seconds: 90)).toIso8601String())
          .order('created_at', ascending: false).limit(1);
      if (pending.isNotEmpty && mounted) {
        unawaited(_showIncomingPkInvitation(Map<String, dynamic>.from(pending.first)));
      }
    } catch (_) {}
  }

  Future<void> _showIncomingPkInvitation(Map<String, dynamic> invitation) async {
    final invitationId = (invitation['id'] as num?)?.toInt();
    final battleId = (invitation['battle_id'] as num?)?.toInt();
    final inviterId = (invitation['inviter_id'] ?? '').toString();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true || !_isHost || !_isLive || _selectedRoomType != 'video' || _roomId == null || _pkInviteDialogShown ||
        invitationId == null || battleId == null || !_handledPkInvitationIds.add(invitationId)) return;
    _pkInviteDialogShown = true;
    var inviterName = 'A ZOONL host';
    var inviterZoonlId = '';
    try {
      final profile = await _supabase.from('user_public_profiles')
          .select('display_name,username,zoonl_id').eq('user_id', inviterId).maybeSingle();
      inviterName = (profile?['display_name'] ?? profile?['username'] ?? inviterName).toString();
      inviterZoonlId = (profile?['zoonl_id'] ?? '').toString();
    } catch (_) {}
    if (!mounted) { _pkInviteDialogShown = false; return; }
    final response = await showDialog<bool>(
      context: context, barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const ui.Color(0xFF241832),
        title: const Text('ZOONL LIVE • PK INVITATION', style: TextStyle(color: ui.Color(0xFFFFD98A), fontWeight: FontWeight.w900)),
        content: Text('$inviterName${inviterZoonlId.isEmpty ? '' : ' • ID $inviterZoonlId'} invited you to a PK match. Accept and open the PK lobby?', style: const TextStyle(color: Colors.white)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('REJECT', style: TextStyle(color: Colors.white70))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ACCEPT')),
        ],
      ),
    );
    var responseProcessed = false;
    try {
      await _supabase.rpc('pk_respond_invitation', params: {'p_invitation_id': invitationId, 'p_accept': response == true});
      responseProcessed = true;
      if (response == true && mounted && _isLive && _roomId != null) await _openPkBattle(initialBattleId: battleId);
    } catch (error) {
      _showMessage('PK invitation could not be processed: ${_readable(error)}');
      _handledPkInvitationIds.remove(invitationId);
    } finally { _pkInviteDialogShown = false; }
  }
  Future<void> _showIncomingGuestInvite(Map<String, dynamic> invitation) async {
    if (!mounted || _guestInviteDialogShown) return;
    _guestInviteDialogShown = true;
    final accept = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const ui.Color(0xFF141E35),
        title: const Text('Guest Seat Invitation',
            style: TextStyle(color: ui.Color(0xFFB9AEFF))),
        content: Text(
          'The host invited you to guest seat ${invitation['seat_number']}. Join this live room as a guest?',
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Decline'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Accept'),
          ),
        ],
      ),
    );

    if (accept == null) return;
    await _respondGuestInvitation(invitation['id'].toString(), accept);
  }

  Future<void> _respondGuestInvitation(String invitationId, bool accept) async {
    final roomId = _roomId;
    if (roomId == null) return;
    try {
      if (accept) {
        final mic = await Permission.microphone.request();
        if (!mic.isGranted) {
          _showMessage('Microphone permission is required to join as a guest.');
          _guestInviteDialogShown = false;
          return;
        }
        if (_selectedRoomType == 'video') {
          await Permission.camera.request();
        }
      }

      final seatId = await _supabase.rpc(
        'room_respond_guest_invitation',
        params: <String, dynamic>{
          'p_invitation_id': invitationId,
          'p_accept': accept,
        },
      );

      if (accept) {
        if (seatId == null) {
          _guestInviteDialogShown = false;
          _showMessage('Guest invitation expired or the seat is no longer available.');
          return;
        }
        await _disconnectLiveKit();
        await _connectLiveKit(roomId);
        if (mounted) {
          setState(() {
            _isGuest = true;
            _guestSeatId = seatId?.toString();
          });
        }
        _showMessage('You joined the live as a guest.');
      } else {
        _guestInviteDialogShown = false;
        _showMessage('Guest invitation declined.');
      }
    } catch (error) {
      _guestInviteDialogShown = false;
      _showMessage('Guest invitation failed: ${_readable(error)}');
    }
  }

  Future<void> _removeGuestSeat(Map<String, dynamic> seat) async {
    final roomId = _roomId;
    final seatId = seat['id']?.toString();
    final guestId = seat['user_id']?.toString();
    if (roomId == null || seatId == null || guestId == null) return;
    try {
      await _supabase.rpc(
        'room_remove_guest',
        params: <String, dynamic>{'p_seat_id': seatId},
      );
      await _supabase.functions.invoke(
        'livekit-kick-guest',
        body: <String, dynamic>{
          'room_id': roomId,
          'participant_identity': guestId,
        },
      );
      await _refreshGuestState();
      _showMessage('Guest removed from the live room.');
    } catch (error) {
      _showMessage('Guest removal failed: ${_readable(error)}');
    }
  }

  Future<void> _requestLiveCall() async {
    final roomId = _roomId;
    if (roomId == null || _isHost || _isGuest) return;
    try {
      const seatNumber = 2; // Valid request placeholder; the RPC assigns the actual seat after host acceptance.
      await _supabase.rpc('room_request_guest_call', params: <String, dynamic>{
        'p_room_id': roomId,
        'p_seat_number': seatNumber,
      });
      _showMessage('Call request sent. You will join after the host accepts.');
    } catch (error) {
      _showMessage('Call request failed: ${_readable(error)}');
    }
  }

  Future<void> _showGuestInviteDialog({int? initialSeatNumber}) async {
    final roomId = _roomId;
    if (roomId == null || !_isHost) return;
    final idController = TextEditingController();
    int seatNumber = initialSeatNumber ?? 1;
    bool videoEnabled = _selectedRoomType == 'video';
    bool audioEnabled = true;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const ui.Color(0xFF141E35),
          title: const Text('Invite Guest', style: TextStyle(color: ui.Color(0xFFB9AEFF))),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: idController,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Guest ZOONL ID',
                  labelStyle: TextStyle(color: Colors.white70),
                ),
              ),
              const SizedBox(height: 10),
              DropdownButton<int>(
                value: seatNumber,
                dropdownColor: const ui.Color(0xFF141E35),
                isExpanded: true,
                items: List<DropdownMenuItem<int>>.generate(
                  _selectedRoomType == 'video' ? 4 : 6,
                  (index) => DropdownMenuItem<int>(
                    value: index + 1,
                    child: Text('Guest Seat ${index + 1}'),
                  ),
                ),
                onChanged: (value) {
                  if (value != null) setDialogState(() => seatNumber = value);
                },
              ),
              if (_selectedRoomType == 'video')
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Guest Video', style: TextStyle(color: Colors.white)),
                  value: videoEnabled,
                  onChanged: (value) => setDialogState(() => videoEnabled = value ?? false),
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Guest Audio', style: TextStyle(color: Colors.white)),
                value: audioEnabled,
                onChanged: (value) => setDialogState(() => audioEnabled = value ?? false),
              ),            ],
          ),          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, <String, dynamic>{
                'zoonl_id': idController.text.trim(),
                'seat_number': seatNumber,
                'video_enabled': videoEnabled,
                'audio_enabled': audioEnabled,
              }),
              child: const Text('Send Invite'),
            ),
          ],
        ),
      ),
    );
    final guestId = (result?['zoonl_id'] ?? '').toString();
    idController.dispose();
    if (result == null || guestId.isEmpty) return;

    try {
      await _supabase.rpc(
        'room_invite_guest',
        params: <String, dynamic>{
          'p_room_id': roomId,
          'p_target_zoonl_id': guestId,
          'p_seat_number': result['seat_number'],
          'p_video_enabled': result['video_enabled'],
          'p_audio_enabled': result['audio_enabled'],
        },
      );
      _showMessage('Guest invitation sent.');
    } catch (error) {
      _showMessage('Could not invite guest: ${_readable(error)}');
    }
  }

  Widget _guestMiniOverlay() {
    final room = _lk;
    if (room == null) return const SizedBox.shrink();

    if (_isGuest) {
      VideoTrack? localTrack;
      for (final publication
          in room.localParticipant?.videoTrackPublications ?? const []) {
        if (publication.track is VideoTrack) {
          localTrack = publication.track as VideoTrack;
          break;
        }
      }
      return Container(
        width: 104,
        height: 128,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const ui.Color(0xFF1B2844),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const ui.Color(0xFFB9AEFF), width: 2),
        ),
        child: Stack(fit: StackFit.expand, children: [
          if (localTrack != null && _cameraEnabled)
            VideoTrackRenderer(localTrack)
          else
            CircleAvatar(
              backgroundColor: const ui.Color(0xFF34234D),
              backgroundImage: (_myAvatarUrl ?? '').startsWith('http')
                  ? NetworkImage(_myAvatarUrl!) : null,
              child: (_myAvatarUrl ?? '').startsWith('http') ? null :
                const Icon(Icons.person, color: Colors.white, size: 34),
            ),
          if (_myFrameUrl.startsWith('http'))
            IgnorePointer(child: Image.network(_myFrameUrl, width: 112, height: 112,
              fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
          Positioned(left: 4, right: 4, bottom: 4,
            child: Text(widget.userName, maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 10))),
        ]),
      );
    }

    if (!_isHost) return const SizedBox.shrink();
    final activeSeats = _guestSeats.where((seat) =>
      seat['user_id'] != null &&
      (seat['seat_status'] == 'occupied' || seat['seat_status'] == 'muted'))
      .take(4).toList();
    if (activeSeats.isEmpty) return const SizedBox.shrink();

    return Container(
      width: 194,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const ui.Color(0xCC1B1430),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const ui.Color(0xFFB9AEFF), width: 1.2),
      ),
      child: GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        childAspectRatio: .78,
        children: activeSeats.map((seat) {
          final participant = room.remoteParticipants[seat['user_id'].toString()];
          VideoTrack? track;
          for (final publication in participant?.videoTrackPublications ?? const []) {
            if (publication.track is VideoTrack) {
              track = publication.track as VideoTrack;
              break;
            }
          }
          final avatar = seat['avatar_url']?.toString() ?? '';
          final name = (seat['display_name'] ?? seat['username'] ?? 'Guest').toString();
          final hostMuted = seat['is_host_muted'] == true;
          return ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Stack(fit: StackFit.expand, children: [
              if (track != null && seat['is_video_enabled'] != false)
                VideoTrackRenderer(track)
              else
                Container(
                  color: const ui.Color(0xFF38264F),
                  alignment: Alignment.center,
                  child: avatar.startsWith('http')
                    ? CircleAvatar(radius: 25, backgroundImage: NetworkImage(avatar))
                    : const Icon(Icons.person, color: Colors.white70, size: 28),
                ),
              if ((seat['frame_url'] ?? '').toString().startsWith('http'))
                IgnorePointer(child: Image.network(seat['frame_url'].toString(),
                  fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
              Positioned(left: 3, right: 3, bottom: 3,
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 9,
                    fontWeight: FontWeight.w800))),
              Positioned(right: 1, top: 1,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 25, height: 25),
                  onPressed: () => _toggleHostGuestMute(seat),
                  icon: Icon(hostMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    color: hostMuted ? Colors.redAccent : Colors.white, size: 15),
                  style: IconButton.styleFrom(backgroundColor: const ui.Color(0xAA241832)),
                )),
            ]),
          );
        }).toList(),
      ),
    );
  }

  void _hideMutedChatMessages(Map<String, dynamic> row) {
    final mutedUserId = row['muted_user_id']?.toString() ?? '';
    if (mutedUserId.isEmpty || !mounted) return;
    setState(() => _messages.removeWhere((message) => message['sender_id'] == mutedUserId));
  }

  // ---------- Realtime: chat + room end ----------
  void _subscribeRealtime(String roomId) {
    _lastGiftSyncAt ??= DateTime.now().toUtc();
    _realtimeRecoveryPaused = false;
    _channel = _supabase
        .channel('live_room_$roomId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'chat_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (payload) => _addIncoming(payload.newRecord),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'zoonl_live_gift_transactions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (payload) => unawaited(_showRemoteGift(payload.newRecord)),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'broadcaster_daily_stars',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'broadcaster_id',
            value: _roomOwnerId ?? _myId ?? '',
          ),
          callback: (_) {
            final hostId = _roomOwnerId ?? (_isHost ? _myId : null);
            if (hostId != null) unawaited(_loadHostStarProgress(hostId));
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'broadcaster_daily_stars',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'broadcaster_id',
            value: _roomOwnerId ?? _myId ?? '',
          ),
          callback: (_) {
            final hostId = _roomOwnerId ?? (_isHost ? _myId : null);
            if (hostId != null) unawaited(_loadHostStarProgress(hostId));
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'live_room_entry_events',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (payload) => unawaited(_showRoomEntry(payload.newRecord)),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'live_room_chat_mutes',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (payload) => _hideMutedChatMessages(payload.newRecord),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'live_room_chat_mutes',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (payload) => _hideMutedChatMessages(payload.newRecord),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'live_rooms',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: roomId,
          ),
          callback: (payload) {
            final row = payload.newRecord;
            if (_selectedRoomType == 'audio') unawaited(_applyRoomMusicState(row));
            if (!_isHost) {
              if (_selectedRoomType == 'audio') {
                final theme = row['audio_theme_code']?.toString() ?? 'aurora';
                if (mounted) setState(() => _audioThemeCode = theme);
              }
              final code = row['video_filter_code']?.toString() ?? 'Natural';
              final strength = (row['video_filter_strength'] as num?)?.toDouble() ?? 0.35;
              if (mounted && _previewFilters.contains(code)) {
                setState(() {
                  _previewFilter = code;
                  _filterStrength = strength.clamp(0.0, 1.0).toDouble();
                });
              }
              if (row['is_live'] == false) {
                _showMessage('Live खत्म हो गया।');
                _leaveViewer();
              }
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'room_guest_seats',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (_) => unawaited(_refreshGuestState()),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'room_guest_seats',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (_) => unawaited(_refreshGuestState()),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'room_guest_call_requests',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (_) => unawaited(_refreshGuestState()),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'room_guest_call_requests',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (_) => unawaited(_refreshGuestState()),
        )
        .subscribe((status, [error]) {
          final state = status.toString().toLowerCase();
          if (!mounted || _roomId != roomId || !_isLive || _realtimeRecoveryPaused) return;
          if (state.contains('subscribed')) {
            _realtimeSubscribed = true;
            _realtimeRecoveryAttempts = 0;
            debugPrint('ZOONL_REALTIME: subscribed to live room $roomId');
            unawaited(_refreshLiveAuthoritativeState(roomId));
          } else if (state.contains('channelerror') || state.contains('timedout')) {
            _realtimeSubscribed = false;
            debugPrint('ZOONL_REALTIME: $state for $roomId: $error');
            _scheduleRealtimeRecovery(roomId);
          }
        });
  }

  void _scheduleRealtimeRecovery(String roomId) {
    if (!mounted || !_isLive || _roomId != roomId || _realtimeRecoveryPaused ||
        _realtimeRecoveryTimer?.isActive == true) return;
    _realtimeRecoveryAttempts++;
    final delaySeconds = (3 * _realtimeRecoveryAttempts).clamp(3, 30).toInt();
    _realtimeRecoveryTimer = Timer(Duration(seconds: delaySeconds), () async {
      _realtimeRecoveryTimer = null;
      if (!mounted || !_isLive || _roomId != roomId || _realtimeRecoveryPaused) return;
      await _closeChannel();
      if (!mounted || !_isLive || _roomId != roomId) return;
      _subscribeRealtime(roomId);
    });
  }

  Future<void> _refreshLiveAuthoritativeState(String roomId) async {
    if (!mounted || !_isLive || _roomId != roomId || _authoritativeRefreshInFlight) return;
    _authoritativeRefreshInFlight = true;
    try {
      final room = await _supabase.from('live_rooms')
          .select('is_live').eq('id', roomId).maybeSingle();
      if (!mounted || !_isLive || _roomId != roomId) return;
      if (room == null || room['is_live'] != true) {
        if (!_isHost) {
          _showMessage('This live room has ended.');
          await _leaveViewer();
        }
        return;
      }
      final chatRows = await _supabase.from('chat_messages')
          .select('*').eq('room_id', roomId)
          .order('created_at', ascending: true).limit(50);
      if (!mounted || _roomId != roomId) return;
      for (final row in chatRows as List) {
        _addIncoming(Map<String, dynamic>.from(row as Map));
      }

      // Postgres Realtime can miss events while a socket is offline. Recover
      // recent gift ledger entries from the database so the room does not lose
      // gift announcements after Wi-Fi/mobile handover.
      final giftSince = (_lastGiftSyncAt ??
              DateTime.now().toUtc().subtract(const Duration(seconds: 30)))
          .subtract(const Duration(seconds: 2));
      final giftRows = await _supabase
          .from('zoonl_live_gift_transactions')
          .select('id,room_id,sender_id,receiver_id,zoonl_gift_id,zoonl_gift_name,coins_spent,created_at')
          .eq('room_id', roomId)
          .gt('created_at', giftSince.toIso8601String())
          .order('created_at', ascending: true)
          .limit(20);
      if (!mounted || _roomId != roomId) return;
      for (final row in giftRows as List) {
        _showRecoveredGiftTransaction(Map<String, dynamic>.from(row as Map));
      }
      _lastGiftSyncAt = DateTime.now().toUtc();

      await _refreshGuestState();
      if (!mounted || _roomId != roomId) return;
      if (_isHost) {
        await _loadHostDiamondBalance(roomId);
        final hostId = _myId;
        if (hostId != null) await _loadHostStarProgress(hostId);
      } else if (_roomOwnerId != null) {
        await _loadHostStarProgress(_roomOwnerId!);
      }
      _onRoomChanged();
    } catch (error) {
      debugPrint('ZOONL_LIVE_STATE_RECOVERY: $error');
    } finally {
      _authoritativeRefreshInFlight = false;
    }
  }

  Future<void> _showRoomEntry(Map<String, dynamic> member) async {
    final userId = member['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    try {
      final profileResults = await Future.wait<dynamic>([
        _supabase.from('user_public_profiles')
            .select('username,zoonl_id').eq('user_id', userId).maybeSingle(),
        _supabase.from('profiles')
            .select('display_name,avatar_url').eq('id', userId).maybeSingle(),
      ]);
      final publicProfile = profileResults[0] as Map<String, dynamic>?;
      final privateProfile = profileResults[1] as Map<String, dynamic>?;
      final code = member['entry_code']?.toString() ?? '';
      // Every arrival is public, even when the member has no paid entry effect.
      // Equipped entry cosmetics decorate the arrival; they do not control visibility.
      Map<String, dynamic>? effect;
      if (code.isNotEmpty) {
        effect = await _supabase.from('zoonl_live_cosmetics')
            .select('zoonl_item_name,media_url,sound_url,color_theme_hex')
            .eq('project_name', 'ZOONL LIVE')
            .eq('zoonl_item_code', code)
            .maybeSingle();
      }
      if (!mounted) return;
      final entrySoundUrl = _resolveGiftAssetUrl(effect?['sound_url']);
      if (entrySoundUrl.isNotEmpty) unawaited(_playGiftSound(entrySoundUrl));
      _entryBannerTimer?.cancel();
      setState(() {
        final displayName = privateProfile?['display_name']?.toString().trim() ?? '';
        final username = publicProfile?['username']?.toString().trim() ?? '';
        _entryBannerName = displayName.isNotEmpty ? displayName
            : username.isNotEmpty ? username
            : 'ID ${publicProfile?['zoonl_id'] ?? 'Member'}';
        _entryBannerEffect = effect?['zoonl_item_name']?.toString() ?? 'Standard Entry';
        _entryBannerMedia = (effect?['media_url']?.toString().trim().isNotEmpty == true)
            ? effect!['media_url'].toString()
            : (code.isNotEmpty ? code : null);
      });
      _entryBannerTimer = Timer(const Duration(seconds: 4), () {
        if (!mounted) return;
        setState(() {
          _entryBannerName = null;
          _entryBannerEffect = null;
          _entryBannerMedia = null;
        });
      });
    } catch (_) {
      // A failed cosmetic lookup must never interrupt room entry or gifting.
    }
  }

  String _nameFor(String? senderId) {
    if (senderId == null) return 'User';
    if (senderId == _myId) return widget.userName;
    if (senderId == _roomOwnerId && _hostDisplayName.isNotEmpty) return _hostDisplayName;
    return _chatNames[senderId] ?? 'User ${senderId.substring(0, 4)}';
  }

  void _addIncoming(Map<String, dynamic> row) {
    if (!mounted) return;

    final id = (row['id'] ?? '').toString();
    if (id.isNotEmpty && !_seenMessageIds.add(id)) return;
    final senderId = row['sender_id']?.toString() ?? '';
    if (senderId.isNotEmpty) unawaited(_loadChatBadge(senderId));

    setState(() {
      _messages.add({
        'sender_id': senderId,
        'name': _nameFor(senderId),
        'message': (row['message'] ?? '').toString(),
        'badge': _chatBadges[senderId] ?? 'NONE',
        'tier': _chatTiers[senderId] ?? 'NONE',
        'chatColor': _chatColorHex[senderId] ?? '',
        'frameMedia': _chatFrameMedia[senderId] ?? '',
        'level': '${_chatLevels[senderId] ?? 1}',
        'avatar': _chatAvatars[senderId] ?? '',
        'userLevelSpec': _chatLevelSpecs[senderId] ?? <String, dynamic>{},
      });
    });
  }

  Future<void> _loadChatModerationAccess() async {
    if (_isHost) {
      if (mounted) setState(() {
        _canModerateChat = true;
        _roomModeratorRole = 'HOST';
        _isZoonlOwner = false;
      });
      return;
    }
    final roomId = _roomId;
    final myId = _myId;
    if (roomId == null || myId == null) return;
    try {
      final results = await Future.wait<dynamic>([
        _supabase.from('room_moderators').select('moderator_role')
          .eq('room_id', roomId).eq('user_id', myId).maybeSingle(),
        _supabase.from('user_prime_memberships').select('prime_tier_id,expires_at')
          .eq('user_id', myId).eq('is_active', true),
      ]);
      final role = results[0] is Map
          ? (results[0] as Map)['moderator_role']?.toString().toUpperCase()
          : null;
      final memberships = results[1] is List ? results[1] as List : const <dynamic>[];
      final now = DateTime.now().toUtc();
      bool activeTierIs(int tierId) => memberships.any((membership) {
        if (membership is! Map) return false;
        final tier = (membership['prime_tier_id'] as num?)?.toInt() ?? 0;
        final expiryRaw = membership['expires_at']?.toString();
        final expiry = expiryRaw == null ? null : DateTime.tryParse(expiryRaw)?.toUtc();
        return tier == tierId && (expiry == null || expiry.isAfter(now));
      });
      final normalizedRole = role?.replaceAll(' ', '_');
      final validRoomRole = normalizedRole == 'ADMIN' || normalizedRole == 'SUPER_ADMIN';
      final hasSvip = activeTierIs(4) || activeTierIs(6);
      final hasVvip = activeTierIs(7) || activeTierIs(8) || activeTierIs(9);
      final tierAllowsModeration = normalizedRole == 'ADMIN'
          ? hasSvip
          : normalizedRole == 'SUPER_ADMIN' && (hasSvip || hasVvip);
      if (mounted) setState(() {
        _canModerateChat = validRoomRole && tierAllowsModeration;
        _isZoonlOwner = false;
        _roomModeratorRole = validRoomRole ? normalizedRole : null;
      });
    } catch (_) {
      if (mounted) setState(() {
        _canModerateChat = false;
        _isZoonlOwner = false;
        _roomModeratorRole = null;
      });
    }
  }

  Future<void> _moderateChatUser(String targetUserId) async {
    final roomId = _roomId;
    if (!_canModerateChat || roomId == null || targetUserId.isEmpty || targetUserId == _myId) return;
    final action = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: const ui.Color(0xFF171126),
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(14),
            child: Text('LIVE CHAT MODERATION',
              style: TextStyle(color: ui.Color(0xFFFFE7B0), fontWeight: FontWeight.w900)),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(alignment: Alignment.centerLeft,
              child: Text('TEMPORARY MUTE', style: TextStyle(
                color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800))),
          ),
          ...<int>[1, 5, 10, 60, 120, 1440].map((minutes) => ListTile(
            leading: const Icon(Icons.volume_off, color: ui.Color(0xFFFF8292)),
            title: Text(minutes < 60
                ? 'Mute for $minutes minute${minutes == 1 ? '' : 's'}'
                : minutes == 60 ? 'Mute for 1 hour'
                : minutes == 120 ? 'Mute for 2 hours'
                : 'Mute for 24 hours'),
            onTap: () => Navigator.pop(sheetContext, minutes),
          )),
          ListTile(
            leading: const Icon(Icons.volume_off, color: ui.Color(0xFFFF8292)),
            title: const Text('Mute until Live ends'),
            onTap: () => Navigator.pop(sheetContext, -1),
          ),
          ListTile(
            leading: const Icon(Icons.volume_up, color: ui.Color(0xFF8CEBFF)),
            title: const Text('Unmute in this room'),
            onTap: () => Navigator.pop(sheetContext, 0),
          ),
        ]),
      ),
    );
    if (action == null) return;
    try {
      await _supabase.rpc('moderate_live_chat_user', params: <String, dynamic>{
        'p_room_id': roomId,
        'p_target_user_id': targetUserId,
        'p_muted': action != 0,
        'p_reason': 'Live room moderator action',
        'p_duration_minutes': action == -1 ? null : (action == 0 ? null : action),
      });
      if (action != 0 && mounted) {
        setState(() => _messages.removeWhere((message) => message['sender_id'] == targetUserId));
      }
      _showMessage(action == 0 ? 'User unmuted.' : 'User muted in this Live room.');
    } catch (error) {
      _showMessage('Moderation failed: ${_readable(error)}');
    }
  }

  Future<void> _openRoomMemberMenu(String targetUserId) async {
    final roomId = _roomId;
    if (roomId == null || targetUserId.isEmpty || targetUserId == _myId || !_canModerateChat) return;
    final isHost = _isHost;
    final isSuper = (_roomModeratorRole ?? '').toUpperCase().replaceAll(' ', '_') == 'SUPER_ADMIN';
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const ui.Color(0xFF171126),
      builder: (sheetContext) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(padding: EdgeInsets.all(14), child: Text('ROOM USER MANAGEMENT', style: TextStyle(color: ui.Color(0xFFFFE7B0), fontWeight: FontWeight.w900))),
        ListTile(leading: const Icon(Icons.volume_off, color: ui.Color(0xFFFF8292)), title: const Text('Chat mute / unmute'), onTap: () => Navigator.pop(sheetContext, 'mute')),
        if (isHost || isSuper) ListTile(leading: const Icon(Icons.person_remove_alt_1, color: Colors.orangeAccent), title: const Text('Kick from this room'), onTap: () => Navigator.pop(sheetContext, 'kick')),
        if (isHost) ListTile(leading: const Icon(Icons.block, color: Colors.redAccent), title: const Text('Permanently blacklist in this room'), onTap: () => Navigator.pop(sheetContext, 'blacklist')),
        if (isHost) ListTile(leading: const Icon(Icons.admin_panel_settings, color: ui.Color(0xFF8CEBFF)), title: const Text('Remove Admin / Super Admin role'), onTap: () => Navigator.pop(sheetContext, 'remove_role')),
        if (isHost || isSuper) ListTile(leading: const Icon(Icons.person_add_alt_1, color: ui.Color(0xFF8CEBFF)), title: const Text('Invite a room Admin'), onTap: () => Navigator.pop(sheetContext, 'invite_admin')),
      ])),
    );
    if (choice == null) return;
    if (choice == 'mute') { await _moderateChatUser(targetUserId); return; }
    if (choice == 'invite_admin') {
      var invitedRole = 'ADMIN';
      if (isHost) {
        final selectedRole = await showModalBottomSheet<String>(
          context: context,
          backgroundColor: const ui.Color(0xFF171126),
          builder: (sheetContext) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(padding: EdgeInsets.all(14), child: Text('CHOOSE ROOM ROLE', style: TextStyle(color: ui.Color(0xFFFFE7B0), fontWeight: FontWeight.w900))),
            ListTile(title: const Text('ADMIN'), subtitle: const Text('Chat mute and room chat moderation'), onTap: () => Navigator.pop(sheetContext,'ADMIN')),
            ListTile(title: const Text('SUPER ADMIN'), subtitle: const Text('Higher-tier room moderation and Admin invitations'), onTap: () => Navigator.pop(sheetContext,'SUPER_ADMIN')),
          ])),
        );
        if (selectedRole == null) return;
        invitedRole = selectedRole;
      }
      final controller = TextEditingController();
      final zoonlId = await showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(
        title: Text('Invite room ' + invitedRole.replaceAll('_',' ')),
        content: TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'User ZOONL ID')),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Send invitation'))],
      ));
      controller.dispose();
      if (zoonlId == null || zoonlId.trim().isEmpty) return;
      try {
        await _supabase.rpc('request_room_moderator', params: <String,dynamic>{'p_room_id':roomId,'p_target_zoonl_id':zoonlId.trim(),'p_moderator_role':invitedRole});
        _showMessage('Room role invitation sent. The user must accept it.');
      } catch (error) { _showMessage('Invitation failed: ${_readable(error)}'); }
      return;
    }
    if (choice == 'remove_role') {
      try {
        await _supabase.rpc('remove_room_moderator_role', params: <String,dynamic>{'p_room_id':roomId,'p_target_user_id':targetUserId});
        _showMessage('Room moderator role removed. You can now manage this user as a regular member.');
      } catch (error) { _showMessage('Role removal failed: ${_readable(error)}'); }
      return;
    }
    int? duration;
    if (choice == 'kick') {
      duration = await showModalBottomSheet<int>(context: context, backgroundColor: const ui.Color(0xFF171126), builder: (sheetContext) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(padding: EdgeInsets.all(14), child: Text('KICK DURATION', style: TextStyle(color: ui.Color(0xFFFFE7B0), fontWeight: FontWeight.w900))),
        ...<int>[5,15,60,360,1440,10080,43200].map((m) => ListTile(title: Text(m < 60 ? '$m minutes' : m < 1440 ? '${m ~/ 60} hours' : m == 1440 ? '24 hours' : m == 10080 ? '7 days' : '30 days'), onTap: () => Navigator.pop(sheetContext,m))),
      ])));
      if (duration == null) return;
    } else {
      final yes = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Text('Blacklist in this room?'),
        content: const Text('This user will be removed from this room and cannot re-enter it until the host removes the blacklist. This does not block their ZOONL account globally.'),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext,false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dialogContext,true), child: const Text('Blacklist'))],
      ));
      if (yes != true) return;
    }
    try {
      await _supabase.rpc('moderate_live_room_member', params: <String,dynamic>{
        'p_room_id':roomId,'p_target_user_id':targetUserId,
        'p_action':choice == 'kick' ? 'KICK' : 'BLACKLIST',
        'p_duration_minutes':duration,'p_reason':'Room moderation action',
      });
      if (mounted) setState(() {
        _messages.removeWhere((message) => message['sender_id'] == targetUserId);
        _guestSeats.removeWhere((seat) => seat['user_id']?.toString() == targetUserId);
      });
      _showMessage(choice == 'kick' ? 'User kicked from this room.' : 'User added to this room blacklist.');
    } catch (error) { _showMessage('Room moderation failed: ${_readable(error)}'); }
  }

  Future<void> _ownerRestrictChatUser(String targetUserId, bool blocked) async {
    if (!_isZoonlOwner || targetUserId.isEmpty || targetUserId == _myId) return;
    final reason = TextEditingController();
    try {
      final publicRow = await _supabase
          .from('user_public_profiles')
          .select('zoonl_id')
          .eq('user_id', targetUserId)
          .maybeSingle();
      final zoonlId = (publicRow?['zoonl_id'] ?? '').toString();
      if (zoonlId.isEmpty || zoonlId == '10001') {
        _showMessage('This account cannot be moderated from this menu.');
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(blocked ? 'Permanently restrict account' : 'Lift account restriction'),
          content: blocked
              ? TextField(
                  controller: reason,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Reason (shown to the user)'),
                )
              : const Text('Restore this user account access?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(blocked ? 'RESTRICT ACCOUNT' : 'LIFT RESTRICTION'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      final raw = await _supabase.rpc('owner_set_user_restriction', params: {
        'p_zoonl_id': zoonlId,
        'p_blocked': blocked,
        'p_reason': blocked ? reason.text.trim() : null,
      });
      if (raw is Map && raw['success'] != true) {
        throw StateError('The server did not confirm the moderation change.');
      }
      if (blocked && mounted) {
        setState(() => _messages.removeWhere((message) => message['sender_id'] == targetUserId));
      }
      _showMessage(blocked ? 'Account restricted by Owner.' : 'Account restriction lifted.');
    } catch (error) {
      _showMessage('Owner moderation failed: ${_readable(error)}');
    } finally {
      reason.dispose();
    }
  }

  void _refreshChatSvipBadges() {
    final ids = _messages
        .map((message) => (message['sender_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();
    for (final id in ids) {
      _chatBadges.remove(id);
      unawaited(_loadChatBadge(id));
    }
  }

  Future<void> _loadChatBadge(String senderId) async {
    if (senderId.isEmpty || _chatBadges.containsKey(senderId)) return;
    _chatBadges[senderId] = 'LOADING';
    try {
      Future<dynamic> safe(Future<dynamic> request) async {
        try { return await request; } catch (_) { return null; }
      }
      final results = await Future.wait<dynamic>([
        safe(_supabase.rpc(
          'get_public_chat_badges',
          params: <String, dynamic>{'p_user_ids': <String>[senderId]},
        )),
        safe(_supabase.rpc(
          'get_public_chat_styles',
          params: <String, dynamic>{'p_user_ids': <String>[senderId]},
        )),
        safe(_supabase.from('profiles').select('user_level').eq('id', senderId).maybeSingle()),
        safe(_supabase.from('user_public_profiles')            .select('username').eq('user_id', senderId).maybeSingle()),
        safe(_supabase.from('profiles')
            .select('display_name,avatar_url,talent_level').eq('id', senderId).maybeSingle()),
        safe(_supabase.from('user_follows').select('id').eq('follower_id', _myId ?? '').eq('following_id', senderId).maybeSingle()),
        safe(_supabase.rpc('get_public_membership_badges', params: <String, dynamic>{'p_user_ids': <String>[senderId]})),
      ]);
      final rows = results[0] is List ? results[0] as List : const [];
      final badge = rows.isNotEmpty && rows.first is Map          ? (rows.first['badge_code'] ?? 'NONE').toString()
          : 'NONE';
      final styleRows = results[1] is List ? results[1] as List : const [];
      final style = styleRows.isNotEmpty && styleRows.first is Map
          ? Map<String, dynamic>.from(styleRows.first as Map) : <String, dynamic>{};
      final tier = (style['tier_code'] ?? 'NONE').toString();
      final chatColor = (style['chat_color_hex'] ?? '').toString();
      final frameMedia = (style['frame_media_url'] ?? '').toString();
      final level = (((results[2] is Map ? (results[2] as Map)['user_level'] : null) as num?)?.toInt() ?? 1).clamp(1, 100).toInt();
      final levelSpecRaw = await safe(_supabase.from('user_levels').select().eq('level', level).maybeSingle());
      final levelSpec = levelSpecRaw is Map ? Map<String, dynamic>.from(levelSpecRaw) : <String, dynamic>{};
      final publicProfile = results[3] is Map ? results[3] as Map<String, dynamic> : null;
      final privateProfile = results[4] is Map ? results[4] as Map<String, dynamic> : null;
      final isFollowing = results.length > 5 && results[5] is Map;
      final membershipRows = results.length > 6 && results[6] is List ? results[6] as List : const [];
      final membershipCodes = membershipRows.whereType<Map>().map((row) => (row['badge_code'] ?? '').toString().toUpperCase()).where((code) => code == 'VIP' || code == 'SVIP' || code == 'VVIP').toSet().toList();
      const membershipPriority = <String, int>{'VVIP': 3, 'SVIP': 2, 'VIP': 1};
      membershipCodes.sort((a, b) => membershipPriority[b]!.compareTo(membershipPriority[a]!));
      if (membershipCodes.isEmpty && badge != 'NONE') membershipCodes.add(badge);
      final wealthStyleRaw = await safe(_supabase.from('user_levels')
          .select('c1_hex,c2_hex,c3_hex,rim_hex,tier_name,chat_label,badge_file,chat_ribbon_border,chat_ribbon_shadow,glow_core')
          .eq('level', level)
          .maybeSingle());
      final wealthStyle = wealthStyleRaw is Map
          ? Map<String, dynamic>.from(wealthStyleRaw) : <String, dynamic>{};
      final ribbonPalette = [wealthStyle['c1_hex'], wealthStyle['c2_hex'], wealthStyle['c3_hex']]
          .whereType<String>().join(',');
      final publicName = publicProfile?['username']?.toString().trim() ?? '';
      final profileName = privateProfile?['display_name']?.toString().trim() ?? '';
      final username = profileName.isNotEmpty ? profileName : publicName;
      final avatar = privateProfile?['avatar_url']?.toString().trim() ?? '';
      final talentLevel = ((privateProfile?['talent_level'] as num?)?.toInt() ?? 1).clamp(1, 50).toInt();
      final talentLevelRaw = await safe(_supabase.from('talent_levels')
          .select('tier').eq('level', talentLevel).maybeSingle());
      final talentTier = ((talentLevelRaw is Map ? talentLevelRaw['tier'] : null) as num?)?.toInt() ?? 1;
      final talentDesignRaw = await safe(_supabase.from('talent_tiers')
          .select('name,shape,gradient_from,gradient_to,rim_color')
          .eq('tier', talentTier).maybeSingle());
      final talentDesign = talentDesignRaw is Map
          ? Map<String, dynamic>.from(talentDesignRaw) : <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _chatBadges[senderId] = badge;
        _chatTiers[senderId] = tier;
        _chatMemberships[senderId] = membershipCodes;
        _chatColorHex[senderId] = chatColor;
        _chatFrameMedia[senderId] = frameMedia;
        _chatLevels[senderId] = level;
        _chatLevelSpecs[senderId] = levelSpec;
        if (isFollowing) { _chatFollowing.add(senderId); } else { _chatFollowing.remove(senderId); }
        if (username.isNotEmpty) _chatNames[senderId] = username;
        if (avatar.startsWith('http')) _chatAvatars[senderId] = avatar;
        for (final item in _messages) {
          if (item['sender_id'] == senderId) {
            item['badge'] = badge;
            item['tier'] = tier;
            item['membershipCodes'] = membershipCodes;
            item['chatColor'] = chatColor;
            item['frameMedia'] = frameMedia;
            item['userLevelSpec'] = levelSpec;
            item['wealthRibbonPalette'] = ribbonPalette;
            item['chatRibbonBorder'] = (wealthStyle['chat_ribbon_border'] ?? wealthStyle['rim_hex'] ?? '').toString();
            item['chatRibbonShadow'] = (wealthStyle['glow_core'] ?? '').toString();
            item['wealthBadgeTitle'] = (wealthStyle['tier_name'] ?? '').toString();
            item['talentLevel'] = '$talentLevel';
            item['talentName'] = (talentDesign['name'] ?? 'Talent').toString();
            item['talentShape'] = (talentDesign['shape'] ?? 'heart').toString();
            item['talentFrom'] = (talentDesign['gradient_from'] ?? '#FB7185').toString();
            item['talentTo'] = (talentDesign['gradient_to'] ?? '#E11D48').toString();
            item['talentRim'] = (talentDesign['rim_color'] ?? '#FDE047').toString();
            item['level'] = '$level';
            if (username.isNotEmpty) item['name'] = username;
            if (avatar.startsWith('http')) item['avatar'] = avatar;
          }
        }
      });
    } catch (_) {
      _chatBadges[senderId] = 'NONE';
      _chatLevels[senderId] = 1;
    }
  }

  String _userLevelBadgeUrl(int level) => '';

  List<ui.Color> _chatRibbonColors(int level) {
    // DB theme is authoritative; this neutral fallback is used only if a row cannot be read.
    return const [ui.Color(0xFF6B6280), ui.Color(0xFF51465A), ui.Color(0xFF332B3D)];
  }

  IconData _chatTalentShapeIcon(String shape) {
    switch (shape.toLowerCase()) {
      case 'diamond': return Icons.diamond_rounded;
      case 'crown': return Icons.workspace_premium_rounded;
      case 'heart': return Icons.favorite_rounded;
      default: return Icons.stars_rounded;
    }
  }

  Widget _chatLevelSticker({
    required String prefix,
    required int level,
    required List<ui.Color> colors,
    required ui.Color rim,
    required IconData marker,
  }) {
    final first = colors.isNotEmpty ? colors.first : const ui.Color(0xFF6B6280);
    final second = colors.length > 1 ? colors[1] : first;
    final third = colors.length > 2 ? colors.last : second;
    return Container(
      height: 16,
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [first, second, third]),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: rim, width: .65),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(marker, size: 8, color: Colors.white),
        const SizedBox(width: 2),
        Text('$prefix$level', style: const TextStyle(color: Colors.white, fontSize: 7, fontWeight: FontWeight.w900,
            shadows: [Shadow(color: ui.Color(0x99503C70), blurRadius: 2)])),
      ]),
    );
  }

  Future<void> _openLiveChatProfile(String senderId) async {
    if (senderId.isEmpty) return;
    try {
      final row = await _supabase.from('user_public_profiles').select('user_id,zoonl_id,username,display_name,avatar_url,country,bio').eq('user_id',senderId).maybeSingle();
      if (!mounted || row == null) return;
      await openZoonlPublicProfile(context, person: Map<String,dynamic>.from(row));
    } catch (error) { _showMessage('Profile could not be opened: ${_readable(error)}'); }
  }

  Future<void> _followFromLiveChat(String senderId) async {
    final myId = _myId;
    if (myId == null || senderId.isEmpty || senderId == myId || _chatFollowing.contains(senderId)) return;
    try {
      await _supabase.from('user_follows').insert({
        'follower_id': myId,
        'following_id': senderId,
      });
      if (mounted) setState(() => _chatFollowing.add(senderId));
      _showMessage('Followed. You now appear in this user’s Followers list.');
    } catch (error) {
      _showMessage('Follow failed: ${_readable(error)}');
    }
  }

  Widget _buildChatLine(Map<String, dynamic> item) {
    final senderId = (item['sender_id'] ?? '').toString();
    final tier = item['tier'] ?? 'NONE';
    final badge = tier == 'VIP' || tier == 'SVIP' || tier == 'VVIP'
        ? tier : (item['badge'] ?? 'NONE');
    final level = int.tryParse(item['level'] ?? '') ?? 1;
    final talentLevel = int.tryParse(item['talentLevel'] ?? '') ?? 1;
    final talentFromValue = int.tryParse((item['talentFrom'] ?? '#FB7185').replaceFirst('#', ''), radix: 16);
    final talentToValue = int.tryParse((item['talentTo'] ?? '#E11D48').replaceFirst('#', ''), radix: 16);
    final talentRimValue = int.tryParse((item['talentRim'] ?? '#FDE047').replaceFirst('#', ''), radix: 16);
    final talentColors = [
      ui.Color(0xFF000000 | (talentFromValue ?? 0x00FB7185)),
      ui.Color(0xFF000000 | (talentToValue ?? 0x00E11D48)),
    ];
    final talentRim = ui.Color(0xFF000000 | (talentRimValue ?? 0x00FDE047));
    List<ui.Color> parsePalette(String rawValue) {
      final parsed = <ui.Color>[];
      for (final raw in rawValue.split(',').take(3)) {
        final hex = raw.trim().replaceFirst('#', '');
        final value = int.tryParse(hex, radix: 16);
        if (value != null) parsed.add(ui.Color(0xFF000000 | value));
      }
      return parsed;
    }
    final customColors = parsePalette(item['chatColor'] ?? '');
    final wealthRibbonColors = parsePalette(item['wealthRibbonPalette'] ?? '');
    final membershipCodes = item['membershipCodes'] is List
        ? (item['membershipCodes'] as List).map((value) => value.toString()).toList()
        : (_chatMemberships[senderId] ?? <String>[badge]);
    final displayBadges = membershipCodes.toSet().toList()
      ..sort((a, b) => const {'VVIP': 3, 'SVIP': 2, 'VIP': 1}[b]!.compareTo(const {'VVIP': 3, 'SVIP': 2, 'VIP': 1}[a]!));
    final isVip = badge == 'VIP' || badge == 'SVIP' || badge == 'VVIP';
    final colors = badge == 'SVIP'
        ? (customColors.length >= 3 ? customColors : const [ui.Color(0xFFFFF0F2), ui.Color(0xFFFF3154), ui.Color(0xFFB50027)])
        : badge == 'VVIP'
            ? (customColors.length >= 3 ? customColors : const [ui.Color(0xFFF4F2FF), ui.Color(0xFFA8D9FF), ui.Color(0xFF5941C9)])
            : badge == 'VIP'
                ? const [ui.Color(0xFFFFF1C9), ui.Color(0xFFE5A83D), ui.Color(0xFF805019)]
                : (customColors.length >= 3 ? customColors : _chatRibbonColors(level));
    // The chat message ribbon is always unlocked by Wealth Level, never by a store purchase.
    final ribbonColors = wealthRibbonColors.length >= 2
        ? wealthRibbonColors
        : _chatRibbonColors(level);
    final borderMatch = RegExp(r'#[0-9a-fA-F]{6}').firstMatch(item['chatRibbonBorder'] ?? '');
    final borderHex = borderMatch?.group(0)?.substring(1);
    final borderValue = borderHex == null ? null : int.tryParse(borderHex, radix: 16);
    final ribbonBorder = borderValue == null ? colors[0] : ui.Color(0xFF000000 | borderValue);
    final shadowRaw = (item['chatRibbonShadow'] ?? '').toString();
    final shadowHex = RegExp(r'#[0-9a-fA-F]{6}').firstMatch(shadowRaw)?.group(0);
    final shadowValue = shadowHex == null ? null : int.tryParse(shadowHex.substring(1), radix: 16);
    final shadowColor = shadowValue == null
        ? colors[1].withOpacity(.22)
        : ui.Color(0xFF000000 | shadowValue).withOpacity(.38);
    final name = item['name'] ?? 'User';
    final initial = name.isEmpty ? 'U' : name.substring(0, 1).toUpperCase();
    final avatar = item['avatar'] ?? '';
    final frameMedia = item['frameMedia'] ?? '';
    final framePath = frameMedia.toLowerCase().split('?').first;
    final showFrameMedia = frameMedia.startsWith('http') &&
        (framePath.endsWith('.png') || framePath.endsWith('.jpg') ||
         framePath.endsWith('.jpeg') || framePath.endsWith('.webp') ||
         framePath.endsWith('.gif'));
    return Container(
      padding: const EdgeInsets.fromLTRB(5, 3, 8, 4),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [ribbonColors[0].withOpacity(.16), ribbonColors[1].withOpacity(.08), Colors.transparent],
        ),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: ribbonBorder.withOpacity(.48), width: .7),
        boxShadow: [BoxShadow(color: shadowColor, blurRadius: 9, spreadRadius: .2)],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(onTap: () => _openLiveChatProfile(senderId), child: SizedBox(
            width: 30, height: 30,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 23, height: 23,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [colors[0], colors[1], colors[2]]),
                    border: Border.all(color: colors[0].withOpacity(.95), width: 1),
                    boxShadow: [BoxShadow(color: colors[0].withOpacity(.45), blurRadius: 7)],
                  ),
                  child: avatar.startsWith('http')
                      ? ClipOval(child: Image.network(avatar, width: 23, height: 23, fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Center(child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)))))
                      : Center(child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900))),
                ),
                if (showFrameMedia)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Image.network(frameMedia, fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                    ),
                  ),
              ],
            ),
          )),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 4, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ...displayBadges.map((code) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: code == 'SVIP'
                            ? const [ui.Color(0xFFFFB7C2), ui.Color(0xFFB50027)]
                            : code == 'VVIP'
                                ? const [ui.Color(0xFFD9F3FF), ui.Color(0xFF5941C9)]
                                : const [ui.Color(0xFFFFE8A8), ui.Color(0xFF9D6A1E)]),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.white.withOpacity(.72), width: .6),
                        boxShadow: [BoxShadow(color: (code == 'SVIP' ? const ui.Color(0xFFFF3154) : code == 'VVIP' ? const ui.Color(0xFF8ABFFF) : const ui.Color(0xFFE5A83D)).withOpacity(.45), blurRadius: 7)],
                      ),
                      child: code == 'SVIP' || code == 'VVIP'
                        ? Image.network(
                            code == 'SVIP'
                              ? 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796898010630.png'
                              : 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/SVIP/1796897553566.png',
                            width: 22, height: 22, fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Text(code, style: const TextStyle(color: Colors.white, fontSize: 7, fontWeight: FontWeight.w900)),
                          )
                        : const Text('VIP', style: TextStyle(color: Colors.white, fontSize: 7, fontWeight: FontWeight.w900)),
                    )),
                    _chatLevelSticker(
                      prefix: 'T',
                      level: talentLevel,
                      colors: talentColors,
                      rim: talentRim,
                      marker: _chatTalentShapeIcon(item['talentShape'] ?? 'heart'),
                    ),
                    if (senderId.isNotEmpty && senderId != _myId)
                      IconButton(
                        tooltip: _chatFollowing.contains(senderId) ? 'Following' : 'Follow user',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: 22, height: 22),
                        onPressed: _chatFollowing.contains(senderId) ? null : () => _followFromLiveChat(senderId),
                        icon: Icon(
                          _chatFollowing.contains(senderId) ? Icons.check_circle : Icons.add_circle,
                          color: _chatFollowing.contains(senderId) ? Colors.white54 : const ui.Color(0xFFFF405D),
                          size: 18,
                        ),
                      ),
                    if (_canModerateChat && senderId.isNotEmpty && senderId != _myId)
                      IconButton(
                        tooltip: 'Room moderation',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: 22, height: 22),
                        icon: const Icon(Icons.more_vert_rounded, color: Colors.white70, size: 18),
                        onPressed: () => _openRoomMemberMenu(senderId),
                      ),
                    if (_isZoonlOwner && senderId.isNotEmpty && senderId != _myId)
                      PopupMenuButton<String>(
                        tooltip: 'Official account moderation',
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.shield_outlined, color: Colors.white70, size: 18),
                        onSelected: (action) => _ownerRestrictChatUser(senderId, action == 'block'),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'block', child: Text('Permanently restrict account')),
                          PopupMenuItem(value: 'unblock', child: Text('Lift account restriction')),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 1),
                LiveRoomChatBubble(
                  spec: UserLevelSpec.fromRow(
                    item['userLevelSpec'] is Map
                        ? Map<String, dynamic>.from(item['userLevelSpec'] as Map)
                        : <String, dynamic>{'level': level},
                  ),
                  username: name,
                  message: (item['message'] ?? '').toString(),
                  isSvip: item['isSvip'] == true || badge == 'SVIP',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _sendMessage() async {
    final roomId = _roomId;
    final myId = _myId;
    final message = _messageController.text.trim();

    if (roomId == null || message.isEmpty) return;

    if (myId == null) {
      _showMessage('Message भेजने के लिए पहले Login करें।');
      return;
    }

    _messageController.clear();

    try {
      final row = await _supabase
          .from('chat_messages')
          .insert({
            'room_id': roomId,
            'sender_id': myId,
            'message': message,
          })
          .select('id, sender_id, message')
          .single();

      // Show it right away; realtime copy is skipped by id.
      _addIncoming(row);
    } catch (error) {
      _showMessage('Message नहीं गया: ${_readable(error)}');
    }
  }

  // ---------- End / leave ----------
  void _startLiveSessionHeartbeat(String roomId) {
    _liveSessionHeartbeatTimer?.cancel();
    _liveSessionHeartbeatTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted || _roomId != roomId || !_isLive) return;
      // Media reconnects must not suppress the host's Supabase session heartbeat.
      unawaited(
        _supabase.rpc(
          'zoonl_live_session_heartbeat',
          params: <String, dynamic>{'p_room_id': roomId},
        ).then((_) {}).catchError((error) {
          debugPrint('ZOONL_LIVE_HEARTBEAT: temporary failure: $error');
        }),
      );
    });
  }

  Future<void> _markRoomEnded(String roomId) async {
    _liveSessionHeartbeatTimer?.cancel();
    _liveSessionHeartbeatTimer = null;
    final now = DateTime.now().toUtc().toIso8601String();

    // Mark the public room offline and close its active session record.
    // Do not swallow database errors: a false "ended" UI while the room
    // remains joinable is exactly the stale-LIVE failure this guards against.
    final room = await _supabase
        .from('live_rooms')
        .update({'is_live': false, 'viewer_count': 0})
        .eq('id', roomId)
        .eq('owner_id', _myId!)
        .select('id')
        .maybeSingle();
    if (room == null) {
      throw StateError('Live room could not be marked offline. Please retry ending the live.');
    }

    try {
      await _supabase
          .from('room_live_sessions')
          .update({
            'session_status': 'ended',
            'ended_at': now,
            'last_heartbeat_at': now,
          })
          .eq('room_id', roomId)
          .eq('session_status', 'live');
    } catch (error) {
      // The room's is_live flag is the public join gate. Session history is
      // secondary and must not prevent the host from leaving an offline room.
      debugPrint('Live session history close failed: $error');
    }
  }

  Future<void> _endLive() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const ui.Color(0xFF171126),
        title: const Text('End this live broadcast?'),
        content: const Text('The room will close for every viewer and all guest seats will be released.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('KEEP LIVE')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.power_settings_new_rounded),
            label: const Text('END LIVE'),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);

    final roomId = _roomId;
    if (roomId != null) {
      for (final seat in _guestSeats) {
        final seatId = seat['id']?.toString();
        if (seatId == null || seat['seat_status'] != 'occupied') continue;
        try {
          await _supabase.rpc(
            'room_remove_guest',
            params: <String, dynamic>{'p_seat_id': seatId},
          );        } catch (_) {}
      }
      try {
        await _markRoomEnded(roomId);
      } catch (error) {
        if (mounted) {
          setState(() => _busy = false);
          _showMessage('Live could not be closed on the server: ${_readable(error)}');
        }
        return;
      }
    }

    await _closeChannel();
    await _disconnectLiveKit();

    if (!mounted) return;
    setState(() {
      _busy = false;
      _isLive = false;
      _isGuest = false;
      _guestSeatId = null;
      _guestSeats.clear();
      _roomId = null;
      _messages.clear();
      _seenMessageIds.clear();
      _messageController.clear();
    });
    _showMessage('Live session ended.');
    if (_selectedRoomType == 'video') unawaited(_initializePreviewCamera());
  }

  Future<void> _leaveViewer({bool confirm = true}) async {
    if (confirm && mounted) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const ui.Color(0xFF21152F),
          title: const Text('Leave this live room?'),
          content: const Text('You will disconnect from this live broadcast.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('STAY'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(dialogContext, true),
              icon: const Icon(Icons.power_settings_new_rounded),
              label: const Text('LEAVE'),
              style: FilledButton.styleFrom(
                backgroundColor: const ui.Color(0xFF6D527F),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    _leavingGuest = true;
    final seatId = _guestSeatId;
    if (_isGuest && seatId != null) {
      try {
        await _supabase.rpc(
          'room_leave_guest_seat',
          params: <String, dynamic>{'p_seat_id': seatId},
        );      } catch (_) {}
    }
    _isGuest = false;
    _guestSeatId = null;
    _leavingGuest = false;
    await _closeChannel();
    await _disconnectLiveKit();

    if (!mounted) return;
    setState(() {
      _isLive = false;
      _roomId = null;
    });
    Navigator.of(context).maybePop();
  }

  Future<void> _closeChannel() async {
    _realtimeRecoveryPaused = true;
    _realtimeSubscribed = false;
    _realtimeRecoveryTimer?.cancel();
    _realtimeRecoveryTimer = null;
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try { await _supabase.removeChannel(channel); } catch (error) {
        debugPrint('ZOONL_REALTIME_REMOVE: $error');
      }
    }
  }

  // ---------- Controls ----------

  Future<void> _openPkBattle({int? initialBattleId}) async {
    if (!_isLive || _selectedRoomType != 'video' || _roomId == null) return;
    if (initialBattleId != null) {
      await _pushPkBattle(initialBattleId: initialBattleId, mode: PkMode.friend);
      return;
    }
    var selectedMode = PkMode.friend;
    var friends = <Map<String, dynamic>>[];
    var loadingFriends = false;
    var sendingInvite = false;
    String? friendError;
    final searchController = TextEditingController();
    var initialFriendLoadStarted = false;
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true,
      backgroundColor: const ui.Color(0xFF21152F),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) => StatefulBuilder(builder: (context, setSheetState) {
        Future<void> loadFriends() async {
          if (loadingFriends || friends.isNotEmpty) return;
          loadingFriends = true;
          setSheetState(() {});
          try {
            final uid = _myId!;
            final edges = await _supabase.from('friendships').select('user_one,user_two')
                .or('user_one.eq.$uid,user_two.eq.$uid');
            final ids = <String>{};
            for (final edge in edges as List) {
              final row = Map<String, dynamic>.from(edge);
              final other = row['user_one']?.toString() == uid ? row['user_two']?.toString() : row['user_one']?.toString();
              if (other != null && other.isNotEmpty) ids.add(other);
            }
            if (ids.isNotEmpty) {
              final rows = await _supabase.from('user_public_profiles')
                  .select('user_id,display_name,username,avatar_url,zoonl_id')
                  .inFilter('user_id', ids.toList()).order('display_name');
              friends = List<Map<String, dynamic>>.from((rows as List).map((e) => Map<String, dynamic>.from(e as Map)));
            }
          } catch (error) {
            friendError = _readable(error);
          } finally {
            loadingFriends = false;
            if (sheetContext.mounted) setSheetState(() {});
          }
        }
        if (!initialFriendLoadStarted) {
          initialFriendLoadStarted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) { if (sheetContext.mounted) unawaited(loadFriends()); });
        }
        Future<void> inviteFriend(Map<String, dynamic> friend) async {
          if (sendingInvite) return;
          final zoonlId = (friend['zoonl_id'] ?? '').toString();
          if (zoonlId.isEmpty) { _showMessage('This friend has no ZOONL ID yet.'); return; }
          sendingInvite = true;
          setSheetState(() {});
          try {
            final battleId = await _supabase.rpc('pk_create_live_battle', params: <String, dynamic>{
              'p_battle_type': 'friend', 'p_max_participants': 2,
              'p_duration_minutes': 5, 'p_room_id': _roomId,
              'p_brand_name': 'ZOONL LIVE',
            });
            await _supabase.rpc('pk_invite_user', params: <String, dynamic>{
              'p_battle_id': battleId, 'p_target_zoonl_id': zoonlId,
            });
            _outgoingPkBattleId = (battleId as num).toInt();
            if (sheetContext.mounted) Navigator.pop(sheetContext);
            _showMessage('PK invitation sent to ${friend['display_name'] ?? friend['username'] ?? 'friend'}.');
          } catch (error) {
            friendError = _readable(error);
            if (sheetContext.mounted) setSheetState(() {});
          } finally {
            sendingInvite = false;
            if (sheetContext.mounted) setSheetState(() {});
          }
        }
        final filtered = friends.where((friend) {
          final q = searchController.text.trim().toLowerCase();
          if (q.isEmpty) return true;
          return (friend['display_name'] ?? friend['username'] ?? '').toString().toLowerCase().contains(q) ||
              (friend['zoonl_id'] ?? '').toString().toLowerCase().contains(q);
        }).toList();
        return SafeArea(child: Padding(
          padding: EdgeInsets.fromLTRB(14, 10, 14, 12 + MediaQuery.of(context).viewInsets.bottom),
          child: SizedBox(height: math.min(MediaQuery.of(context).size.height * .58, 430),
            child: Column(children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(5))),
              const SizedBox(height: 10),
              const Text('PK BATTLE', style: TextStyle(color: ui.Color(0xFFFFE0A0), fontWeight: FontWeight.w900, fontSize: 14)),
              const SizedBox(height: 9),
              Row(children: [
                Expanded(child: _pkLaunchOption(icon: Icons.people_alt_rounded, title: 'Friend PK', subtitle: 'Choose a friend below', onTap: () {
                  selectedMode = PkMode.friend; setSheetState(() {}); unawaited(loadFriends());
                })),
                const SizedBox(width: 6),
                Expanded(child: _pkLaunchOption(icon: Icons.groups_rounded, title: 'Party PK', subtitle: 'Up to six hosts', onTap: () {
                  selectedMode = PkMode.sixPlayer; setSheetState(() {});
                })),
                const SizedBox(width: 6),
                Expanded(child: _pkLaunchOption(icon: Icons.shuffle_rounded, title: 'Random PK', subtitle: 'Find a live host', onTap: () {
                  selectedMode = PkMode.random; setSheetState(() {});
                })),
              ]),
              const SizedBox(height: 9),
              if (selectedMode == PkMode.friend) ...[
                TextField(controller: searchController, onChanged: (_) => setSheetState(() {}),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Find friend by name or ZOONL ID',
                    hintStyle: const TextStyle(color: Colors.white54, fontSize: 11),
                    prefixIcon: const Icon(Icons.search, color: Colors.white60, size: 18),
                    filled: true, fillColor: const ui.Color(0xFF38284D),
                    contentPadding: const EdgeInsets.symmetric(vertical: 7),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none))),
                const SizedBox(height: 6),
                Expanded(child: loadingFriends
                  ? const Center(child: ZoonlBrandLoader())
                  : friendError != null
                    ? Center(child: Text(friendError!, style: const TextStyle(color: Colors.redAccent)))
                    : friends.isEmpty
                      ? Center(child: Text('No ZOONL Friends found.', style: const TextStyle(color: Colors.white60)))
                      : ListView.builder(itemCount: filtered.length, itemBuilder: (_, i) {
                          final friend = filtered[i];
                          final avatar = (friend['avatar_url'] ?? '').toString();
                          final name = (friend['display_name'] ?? friend['username'] ?? 'Friend').toString();
                          return ListTile(dense: true,
                            leading: CircleAvatar(backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                              child: avatar.startsWith('http') ? null : const Icon(Icons.person)),
                            title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                            subtitle: Text('ZOONL ID: ${friend['zoonl_id'] ?? 'Not set'}', style: const TextStyle(color: Colors.white60, fontSize: 10)),
                            trailing: sendingInvite ? const SizedBox(width: 18,height: 18,child: ZoonlBrandLoader(strokeWidth: 2))
                              : const Icon(Icons.person_add_alt_1, color: ui.Color(0xFFFFD36A)),
                            onTap: sendingInvite ? null : () => inviteFriend(friend));
                        })),
              ] else ...[
                const Spacer(),
                Text(selectedMode == PkMode.random ? 'Random PK searches for another live video host.' : 'Party PK opens the six-player lobby.',
                  style: const TextStyle(color: Colors.white70, fontSize: 11)),
                const SizedBox(height: 10),
                SizedBox(width: double.infinity, child: FilledButton(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    unawaited(_pushPkBattle(mode: selectedMode));
                  },
                  child: Text(selectedMode == PkMode.random ? 'START RANDOM SEARCH' : 'OPEN PARTY LOBBY'))),
                const Spacer(),
              ],
            ]),
          ),
        ));
      }),
    );
    searchController.dispose();
  }

  Future<void> _pushPkBattle({int? initialBattleId, required PkMode mode}) async {
    LocalVideoTrack? sourceVideoTrack;
    LocalAudioTrack? sourceAudioTrack;
    for (final publication in _lk?.localParticipant?.videoTrackPublications ?? const []) {
      final track = publication.track;
      if (track is LocalVideoTrack) { sourceVideoTrack = track; break; }
    }
    for (final publication in _lk?.localParticipant?.audioTrackPublications ?? const []) {
      final track = publication.track;
      if (track is LocalAudioTrack) { sourceAudioTrack = track; break; }
    }
    await Navigator.of(context).push<void>(PageRouteBuilder<void>(
      opaque: false,
      pageBuilder: (_, __, ___) => PkBattleScreen(
        currentUserName: widget.userName, currentUserId: widget.userId,
        roomId: _roomId!, initialBattleId: initialBattleId, initialMode: mode,
        canCreateBattle: _isHost, embeddedInLiveRoom: true, sourceVideoTrack: sourceVideoTrack,
        sourceAudioTrack: sourceAudioTrack, sourceCameraEnabled: _cameraEnabled,
        sourceMicEnabled: _microphoneEnabled,
      ),
    ));
    if (mounted) unawaited(_checkPendingPkInvitations());
  }

  Widget _pkLaunchOption({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Material(
        color: const ui.Color(0xFF38264C),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            child: Row(children: [
              Container(width: 38, height: 38,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [ui.Color(0xFFB35DEB), ui.Color(0xFF5A9FE8)]),
                  borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: Colors.white, size: 21)),
              const SizedBox(width: 11),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 10)),
              ])),
              const Icon(Icons.chevron_right_rounded, color: ui.Color(0xFFFFE0A0)),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _showPrivacySettings() async {
    if (!_isHost || _roomId == null) return;
    var privateValue = _privateRoom;
    var lockedValue = _lockedRoom;
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const ui.Color(0xFF141E35),
          title: const Text('Live Privacy Settings', style: TextStyle(color: ui.Color(0xFFB9AEFF))),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Private Room', style: TextStyle(color: Colors.white)),
              value: privateValue, onChanged: !_canUsePrivateRooms ? null : (v) => setDialogState(() { privateValue = v; if (v) lockedValue = true; })),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Lock Room', style: TextStyle(color: Colors.white)),
              value: lockedValue, onChanged: !_canUsePrivateRooms ? null : (v) => setDialogState(() => lockedValue = v)),
            const Text('Only invited members or approved guest seats can enter a private or locked room.',
              style: TextStyle(color: Colors.white60, fontSize: 11)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (save != true) return;
    try {
      await _supabase.from('live_rooms').update({
        'is_private': privateValue, 'is_locked': lockedValue || privateValue,
      }).eq('id', _roomId!).eq('owner_id', _myId!);
      if (!mounted) return;
      setState(() { _privateRoom = privateValue; _lockedRoom = lockedValue || privateValue; });
      _showMessage('Room privacy updated.');
    } catch (error) {
      _showMessage('Privacy update failed: ${_readable(error)}');
    }
  }

  Future<void> _showPrivateRoomInvite() async {
    if (!_isHost || _roomId == null) return;
    final controller = TextEditingController();
    final zoonlId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const ui.Color(0xFF141E35),
        title: const Text('Invite by ZOONL ID', style: TextStyle(color: ui.Color(0xFFB9AEFF))),
        content: TextField(controller: controller, keyboardType: TextInputType.number,
          style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'Member ZOONL ID')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Send Invite')),
        ],
      ),
    );
    controller.dispose();
    if (zoonlId == null || zoonlId.isEmpty) return;
    try {
      await _supabase.rpc('private_room_invite_by_zoonl_id', params: {
        'p_room_id': _roomId, 'p_target_zoonl_id': zoonlId,
      });
      _showMessage('Private room invitation sent.');
    } catch (error) {
      _showMessage('Invite failed: ${_readable(error)}');
    }
  }

  String _resolveGiftAssetUrl(dynamic value) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return '';
    final uri = Uri.tryParse(raw);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) return raw;
    final path = raw.replaceFirst(RegExp(r'^/?zoonl-assets/'), '').replaceFirst(RegExp(r'^/?storage/v1/object/public/zoonl-assets/'), '');
    return _supabase.storage.from('zoonl-assets').getPublicUrl(path);
  }

  Future<List<Map<String, dynamic>>> _loadLiveGifts() async {
    // Use the existing ZOONL LIVE catalogue consumed by zoonl_send_live_gift.
    final rows = await _supabase.from('zoonl_live_gifts')
      .select('id,zoonl_gift_code,zoonl_gift_name,category,original_sound_fx,image_url,preview_url,animation_url,animation_3d_url,asset_path,sound_url,coin_price,creator_remuneration_coins,reward_points,broadcast_duration_sec')
      .eq('is_active', true).order('sort_order', ascending: true);
    return (rows as List).map((row) {
      final source = Map<String, dynamic>.from(row as Map);
      final image = _resolveGiftAssetUrl(source['image_url']);
      final preview = _resolveGiftAssetUrl(source['preview_url']);
      final animation = _resolveGiftAssetUrl(source['animation_url']);
      final animation3d = _resolveGiftAssetUrl(source['animation_3d_url']);
      final displayImage = image.isNotEmpty ? image : preview;
      return <String, dynamic>{
        'id': source['id'],
        'zoonl_gift_code': source['zoonl_gift_code'],
        'gift_name': source['zoonl_gift_name'],
        'category': source['category'] ?? 'General',
        'catalog_section': (source['zoonl_gift_code'] ?? '').toString().startsWith('CATALOG_')
            ? ((source['category'] ?? '').toString() == '3D Premium' ? '3D PREMIUM' : 'GENERAL')
            : 'CLASSIC 25',
        'original_sound_fx': source['original_sound_fx'] ?? '',
        // Keep thumbnail, preview, room animation and 3D model distinct.
        'image_url': displayImage,
        'preview_url': preview.isNotEmpty ? preview : displayImage,
        'animation_url': animation,
        'animation_3d_url': animation3d,
        'asset_path': source['asset_path'],
        'sound_url': _resolveGiftAssetUrl(source['sound_url']),
        'coin_price': source['coin_price'],
        'diamond_value': source['creator_remuneration_coins'],
        'broadcast_duration_sec': source['broadcast_duration_sec'],
        'reward_points': source['reward_points'],
      };
    }).toList();
  }

  String _formatCompactGiftCoins(int value) {
    if (value >= 1000000) {
      final millions = value / 1000000;
      return '${millions == millions.roundToDouble() ? millions.toStringAsFixed(0) : millions.toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      final thousands = value / 1000;
      return '${thousands == thousands.roundToDouble() ? thousands.toStringAsFixed(0) : thousands.toStringAsFixed(1)}K';
    }
    return value.toString();
  }

  Future<void> _previewGift(Map<String, dynamic> gift) async {
    final animation = (gift['animation_url'] ?? '').toString().trim();
    final preview = (gift['preview_url'] ?? gift['image_url'] ?? '').toString().trim();
    final media = animation.isNotEmpty ? animation : preview;
    VideoPlayerController? video;
    AudioPlayer? audio;
    final path = media.toLowerCase().split('?').first;
    final isVideo = path.endsWith('.mp4') || path.endsWith('.webm') ||
        path.endsWith('.mov') || path.endsWith('.m4v');
    try {
      if (isVideo) {
        video = VideoPlayerController.networkUrl(Uri.parse(media));
        await video.initialize();
        await video.setLooping(false);
        await video.play();
      }
      final sound = (gift['sound_url'] ?? '').toString().trim();
      if (sound.isNotEmpty) {
        audio = AudioPlayer();
        await audio.setUrl(sound);
        await audio.play();
      }
      if (!mounted) return;
      if (video != null || audio != null) {
        Future<void>.delayed(const Duration(seconds: 2), () async {
          try { await video?.pause(); } catch (_) {}
          try { await audio?.stop(); } catch (_) {}
        });
      }
      await showDialog<void>(
        context: context,
        barrierColor: const ui.Color(0xCC101020),
        builder: (dialogContext) => Dialog(
          backgroundColor: const ui.Color(0xFFF8F4FF),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text((gift['gift_name'] ?? 'Gift Preview').toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: ui.Color(0xFF49336F), fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 12),
                if (video != null)
                  AspectRatio(
                    aspectRatio: video.value.aspectRatio > 0 ? video.value.aspectRatio : 1,
                    child: ClipRRect(borderRadius: BorderRadius.circular(14), child: VideoPlayer(video)),
                  )
                else if (media.isNotEmpty)
                  SizedBox(height: 230, child: Image.network(media, fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard, size: 72, color: ui.Color(0xFF8B64C7))))
                else
                  const SizedBox(height: 180, child: Center(child: Icon(Icons.card_giftcard, size: 72, color: ui.Color(0xFF8B64C7)))),
                const SizedBox(height: 10),
                Text('${_formatCompactGiftCoins((gift['coin_price'] as num?)?.toInt() ?? 0)} coins',
                  style: const TextStyle(color: ui.Color(0xFF7955A8), fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('CLOSE PREVIEW'),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) _showMessage('Gift preview could not play: ${_readable(error)}');
    } finally {
      await video?.dispose();
      await audio?.dispose();
    }
  }

  Future<Map<String, dynamic>?> _chooseAudioGiftRecipient() async {
    final recipients = _guestSeats.where((seat) =>
      (seat['seat_status'] == 'occupied' || seat['seat_status'] == 'muted') &&
      seat['user_id'] != null && seat['user_id'].toString() != _myId).toList()
      ..sort((a,b) => ((a['seat_number'] as num?)?.toInt() ?? 0)
          .compareTo((b['seat_number'] as num?)?.toInt() ?? 0));
    if (recipients.isEmpty || !mounted) {
      _showMessage('No other occupied seat is available for gifting.');
      return null;
    }
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: const ui.Color(0xFF241832),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) => SafeArea(child: SizedBox(
        height: math.min(MediaQuery.of(sheetContext).size.height * .62, 480),
        child: Column(children: [
          const Padding(padding: EdgeInsets.all(14), child: Text(
            'SEND GIFT TO A SEAT',
            style: TextStyle(color: ui.Color(0xFFFFE0A0), fontWeight: FontWeight.w900))),
          Expanded(child: ListView.builder(
            itemCount: recipients.length,
            itemBuilder: (_, index) {
              final seat = recipients[index];
              final avatar = (seat['avatar_url'] ?? '').toString();
              final number = (seat['seat_number'] as num?)?.toInt() ?? 0;
              return ListTile(
                leading: CircleAvatar(
                  backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                  child: avatar.startsWith('http') ? null : const Icon(Icons.person, color: Colors.white)),
                title: Text((seat['display_name'] ?? 'ZOONL User').toString(),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                subtitle: Text('Seat $number • ID ${seat['zoonl_id'] ?? 'Not set'}',
                  style: const TextStyle(color: Colors.white60, fontSize: 10)),
                trailing: const Icon(Icons.card_giftcard_rounded, color: ui.Color(0xFFFFD36A)),
                onTap: () => Navigator.pop(sheetContext, <String, dynamic>{
                  'user_id': seat['user_id'].toString(),
                  'display_name': (seat['display_name'] ?? 'ZOONL User').toString(),
                }),
              );
            },
          )),
        ]),
      )),
    );
  }

  Future<void> _openGiftPanel({String? receiverId, String? receiverName}) async {
    final roomId = _roomId;
    String? giftReceiverId = receiverId ?? _roomOwnerId;
    String giftReceiverName = receiverName ?? (_hostDisplayName.isNotEmpty ? _hostDisplayName : 'Host');
    if (_selectedRoomType == 'audio' && receiverId == null) {
      final selectedRecipient = await _chooseAudioGiftRecipient();
      if (selectedRecipient == null) return;
      giftReceiverId = selectedRecipient['user_id']?.toString();
      giftReceiverName = (selectedRecipient['display_name'] ?? 'ZOONL User').toString();
    }
    if (roomId == null || !_isLive || _giftLoading) return;
    setState(() => _giftLoading = true);
    try {
      _giftCatalog = await _loadLiveGifts();
    } catch (error) {
      if (mounted) { setState(() => _giftLoading = false); _showMessage('Gift catalogue could not load: ${_readable(error)}'); }
      return;
    }
    if (!mounted) return;
    setState(() => _giftLoading = false);
    var eventRows = <Map<String, dynamic>>[];
    try {
      final rows = await _supabase
          .from('live_events')
          .select('id,title,description,event_type,starts_at,ends_at,status')
          .inFilter('status', ['upcoming', 'active'])
          .gte('ends_at', DateTime.now().toUtc().toIso8601String())
          .order('starts_at', ascending: true)
          .limit(5);
      eventRows = (rows as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
    } catch (_) {
      // Event discovery is independent from the gift transaction flow.
    }
    var category = 'ALL';
    var quantity = 1;
    var sending = false;
    Map<String, dynamic>? selectedGift = _giftCatalog.isEmpty ? null : _giftCatalog.first;
    var availableCoins = 0;
    final senderIdForBalance = _myId;
    if (senderIdForBalance != null) {
      try {
        final wallet = await _supabase.from('wallets').select('coins')
            .eq('user_id', senderIdForBalance).maybeSingle();
        availableCoins = (wallet?['coins'] as num?)?.toInt() ?? 0;
      } catch (_) {
        availableCoins = 0;
      }
    }
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, backgroundColor: const ui.Color(0xFF70588F),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          const categories = <String>['ALL', 'GENERAL', '3D PREMIUM', 'CLASSIC 25'];
          final visible = category == 'ALL' ? _giftCatalog : _giftCatalog.where((g) => (g['catalog_section'] ?? 'GENERAL').toString() == category).toList();
          Future<void> sendSelectedGift() async {
            final gift = selectedGift;
            if (gift == null || sending || giftReceiverId == null) return;
            setSheetState(() => sending = true);
            try {
              final senderId = _myId;
              final receiverId = giftReceiverId;
              if (senderId == null || receiverId == null || senderId == receiverId) {
                throw StateError('Choose another active room participant as the gift recipient.');
              }
              var sentCount = 0;
              var spentCoins = 0;
              for (var giftIndex = 0; giftIndex < quantity; giftIndex++) {
                final response = await _supabase.rpc('zoonl_send_live_gift', params: {
                  'p_sender_id': senderId,
                  'p_receiver_id': receiverId,
                  'p_zoonl_gift_code': gift['zoonl_gift_code'],
                  'p_room_id': roomId,
                });
                final result = response is Map
                    ? Map<String, dynamic>.from(response)
                    : <String, dynamic>{};
                if (result['success'] != true) {
                  throw StateError((result['message'] ?? 'Gift transaction was rejected.').toString());
                }
                sentCount++;
                spentCoins += ((result['coins_spent'] as num?)?.toInt() ??
                    (gift['coin_price'] as num? ?? 0).toInt());
              }
              _setGiftBanner({
                'gift_name': gift['gift_name'],
                'image_url': gift['image_url'],
                'media_url': (gift['animation_url'] ?? '').toString().isNotEmpty
                    ? gift['animation_url'] : (gift['preview_url'] ?? gift['image_url']),
                'sound_url': gift['sound_url'],
                'broadcast_duration_sec': gift['broadcast_duration_sec'],
                'sender_name': widget.userName,
                'receiver_name': giftReceiverName,
                'receiver_id': receiverId,
                'quantity': sentCount,
                'total_coins': spentCoins,
              });
              _playGiftSound((gift['sound_url'] ?? '').toString());
              _addGiftAnnouncement(
                senderId: senderId,
                senderName: widget.userName,
                receiverName: giftReceiverName,
                giftName: (gift['gift_name'] ?? 'Gift').toString(),
                quantity: sentCount,
              );
              try {
                final wallet = await _supabase.from('wallets').select('coins')
                    .eq('user_id', senderId).maybeSingle();
                availableCoins = (wallet?['coins'] as num?)?.toInt() ?? availableCoins;
              } catch (_) {
                availableCoins = math.max(0, availableCoins - spentCoins);
              }
              if (mounted) _showMessage('Gift sent: ${gift['gift_name']} ×$sentCount');
              if (sheetContext.mounted) Navigator.pop(sheetContext);
            } catch (error) {
              if (mounted) _showMessage('Gift not sent: ${_readable(error)}');
              setSheetState(() => sending = false);
            }
          }
          return SafeArea(child: SizedBox(
            height: MediaQuery.of(context).size.height * .78,
            child: Column(children: [
              Padding(padding: const EdgeInsets.all(14), child: Row(children: [
                Expanded(child: Text('GIFTS FOR ${giftReceiverName.toUpperCase()}', style: const TextStyle(color: ui.Color(0xFFB9AEFF), fontWeight: FontWeight.w900, fontSize: 15))),
                if (_isTrustedOwner)
                  TextButton.icon(
                    onPressed: () => Navigator.of(sheetContext).push<void>(
                      MaterialPageRoute<void>(builder: (_) => const EventControlScreen()),
                    ),
                    icon: const Icon(Icons.event_available, size: 16),
                    label: const Text('EVENTS'),
                  ),
                IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close, color: Colors.white)),
              ])),
              if (eventRows.isNotEmpty)
                SizedBox(
                  height: 82,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: eventRows.map((event) => Container(
                      width: 230,
                      margin: const EdgeInsets.only(right: 8, bottom: 7),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [ui.Color(0xFF8E75B5), ui.Color(0xFF4F8197)]),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const ui.Color(0xFF8F7BFF).withOpacity(.55)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(event['title'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                          const SizedBox(height: 4),
                          Text(
                            '${event['event_type'].toString().toUpperCase()} • ${event['status'].toString().toUpperCase()}',
                            style: const TextStyle(color: ui.Color(0xFFB9AEFF), fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                          Expanded(child: Text(event['description']?.toString() ?? '',
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white70, fontSize: 10))),
                        ],
                      ),
                    )).toList(),
                  ),
                ),
              if (_isHost)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Text('Host view: catalogue preview only. Viewers send gifts to the host.',
                    style: TextStyle(color: Colors.white60, fontSize: 11)),
                ),
              Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 5), child: Align(alignment: Alignment.centerLeft,
                child: Text('$category GIFTS • ${visible.length}', style: const TextStyle(color: ui.Color(0xFFFFE39A), fontSize: 11, fontWeight: FontWeight.w900)))),
              SizedBox(height: 42, child: ListView(scrollDirection: Axis.horizontal, children: categories.map((c) =>
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(
                  label: Text(c), selected: category == c, onSelected: (_) => setSheetState(() => category = c),
                ))).toList())),
              if (selectedGift != null)
                Container(
                  height: 124,
                  margin: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [ui.Color(0xFF4B367B), ui.Color(0xFF8D5FB4), ui.Color(0xFFB77B9F)]),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const ui.Color(0xFFFFD98A), width: 1.2),
                  ),
                  child: Row(children: [
                    SizedBox(width: 76, height: 100,
                      child: (() {
                        final thumb = (selectedGift!['image_url'] ?? selectedGift!['preview_url'] ?? '').toString();
                        final path = Uri.tryParse(thumb)?.path.toLowerCase() ?? thumb.toLowerCase();
                        final isVideo = path.endsWith('.mp4') || path.endsWith('.webm') ||
                            path.endsWith('.mov') || path.endsWith('.m4v');
                        return thumb.isNotEmpty && !isVideo
                            ? Image.network(thumb, width: 76, height: 100, fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard, color: Colors.white, size: 44))
                            : const Icon(Icons.card_giftcard, color: Colors.white, size: 44);
                      })()),
                    const SizedBox(width: 10),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text((selectedGift!['gift_name'] ?? 'Gift').toString(), maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
                        const SizedBox(height: 4),
                        Text('${_formatCompactGiftCoins((selectedGift!['coin_price'] as num?)?.toInt() ?? 0)} coins',
                          style: const TextStyle(color: ui.Color(0xFFFFE39A), fontWeight: FontWeight.w800, fontSize: 11)),
                        const SizedBox(height: 3),
                      ],
                    )),

                  ]),
                ),
              Expanded(child: visible.isEmpty
                ? const Center(child: Text('No active gifts in this category.', style: TextStyle(color: Colors.white70)))
                : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: .78),
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final gift = visible[index];
                    final imageUrl = (gift['image_url'] ?? gift['preview_url'] ?? '').toString().trim();
                    final animationUrl = (gift['animation_url'] ?? '').toString().trim();
                    final imagePath = Uri.tryParse(imageUrl)?.path.toLowerCase() ?? imageUrl.toLowerCase();
                    final imageIsVideo = imagePath.endsWith('.mp4') || imagePath.endsWith('.webm') ||
                        imagePath.endsWith('.mov') || imagePath.endsWith('.m4v');
                    return InkWell(
                      onTap: sending ? null : () {
                        setSheetState(() => selectedGift = gift);
                        unawaited(_previewGift(gift));
                      },
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          gradient: selectedGift?['id'] == gift['id']
                              ? const LinearGradient(colors: [ui.Color(0xFF7555A6), ui.Color(0xFF3F6D83)])
                              : const LinearGradient(colors: [ui.Color(0xFF342A54), ui.Color(0xFF202C4C)]),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: selectedGift?['id'] == gift['id']
                              ? const ui.Color(0xFFFFD98A) : const ui.Color(0xFFB9AEFF).withOpacity(.28), width: selectedGift?['id'] == gift['id'] ? 1.5 : .8)),
                        child: Column(children: [
                          Expanded(child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (imageUrl.isNotEmpty && !imageIsVideo)
                                Image.network(imageUrl, width: 94, height: 94, fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard, size: 42, color: ui.Color(0xFFFFD98A)))
                              else
                                Container(
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(9),
                                    gradient: const LinearGradient(
                                      colors: [ui.Color(0xFFB59BD8), ui.Color(0xFF79B4C2)],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                  ),
                                  child: const Icon(Icons.card_giftcard, size: 42, color: ui.Color(0xFFFFD98A)),
                                ),
                              if (animationUrl.isNotEmpty)
                                const Positioned(
                                  right: 2,
                                  bottom: 2,
                                  child: Icon(Icons.play_circle_fill_rounded, size: 18, color: ui.Color(0xFFFFE39A)),
                                ),
                            ],
                          )),
                          Text((gift['gift_name'] ?? 'Gift').toString(), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 11)),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.monetization_on_rounded,
                                  color: ui.Color(0xFFFFD36A), size: 14),
                              const SizedBox(width: 3),
                              Text('${gift['coin_price'] ?? 0}',
                                  style: const TextStyle(
                                      color: ui.Color(0xFFB9AEFF), fontSize: 10)),
                            ],
                          ),
                        ]),
                      ),
                    );
                  },
                )),
              Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 12), child: Row(children: [
                const Text('Qty', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                IconButton(onPressed: quantity > 1 && !sending ? () => setSheetState(() => quantity--) : null, icon: const Icon(Icons.remove_circle_outline, color: Colors.white)),
                Text('$quantity', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                IconButton(onPressed: quantity < 99 && !sending ? () => setSheetState(() => quantity++) : null, icon: const Icon(Icons.add_circle_outline, color: Colors.white)),
                const Spacer(),
                Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                  const Text('YOUR COINS', style: TextStyle(color: Colors.white60, fontSize: 8, fontWeight: FontWeight.w800)),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 17),
                    const SizedBox(width: 3),
                    Text(_formatCompactGiftCoins(availableCoins),
                      style: const TextStyle(color: ui.Color(0xFFFFE39A), fontWeight: FontWeight.w900, fontSize: 12)),
                  ]),
                ]),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: sending || selectedGift == null || giftReceiverId == null || giftReceiverId == _myId ? null : sendSelectedGift,
                  icon: sending
                      ? const SizedBox(width: 14, height: 14, child: ZoonlBrandLoader(strokeWidth: 2))
                      : const Icon(Icons.card_giftcard, size: 16),
                  label: Text(sending ? 'SENDING' : 'SEND'),
                ),
              ])),
            ]),
          ));
        },
      ),
    );
  }

  void _setGiftBanner(Map<String, dynamic> data) {
    _giftBannerTimer?.cancel();
    _entryBannerTimer?.cancel();
    if (!mounted) return;
    final requestedDuration = (data['broadcast_duration_sec'] as num?)?.toInt() ?? 6;
    final displayDuration = Duration(seconds: requestedDuration.clamp(3, 60).toInt());
    setState(() {
      _giftBanner = data;
      final receiverId = data['receiver_id']?.toString();
      if (receiverId != null && receiverId.isNotEmpty) {
        final previous = _seatGiftOverlays[receiverId];
        final previousCoins = (previous?['seat_total_coins'] as num?)?.toInt() ?? 0;
        final currentCoins = (data['total_coins'] as num?)?.toInt() ?? 0;
        _seatGiftOverlays[receiverId] = <String, dynamic>{
          ...data,
          'seat_total_coins': previousCoins + currentCoins,
        };
      }
    });
    _seatGiftOverlayTimer?.cancel();
    _seatGiftOverlayTimer = Timer(displayDuration, () {
      if (mounted) setState(() => _seatGiftOverlays.clear());
    });
    _giftBannerTimer = Timer(displayDuration, () {
      if (mounted) setState(() { _giftBanner = null; _seatGiftOverlays.clear(); });
    });
  }

  void _showRecoveredGiftTransaction(Map<String, dynamic> row) {
    final transactionId = row['id']?.toString();
    if (transactionId != null && !_seenGiftTransactionIds.add(transactionId)) return;
    if (_seenGiftTransactionIds.length > 500) {
      _seenGiftTransactionIds.remove(_seenGiftTransactionIds.first);
    }
    final senderId = row['sender_id']?.toString() ?? '';
    final receiverId = row['receiver_id']?.toString() ?? '';
    if (senderId.isEmpty || senderId == _myId) return;
    final giftName = (row['zoonl_gift_name'] ?? 'ZOONL LIVE Gift').toString();
    final senderName = _chatNames[senderId] ?? 'Viewer';
    final receiverName = receiverId == _myId
        ? widget.userName
        : (_chatNames[receiverId] ?? _hostDisplayName);
    _setGiftBanner({
      'gift_name': giftName,
      'image_url': '',
      'media_url': '',
      'broadcast_duration_sec': 3,
      'sender_name': senderName,
      'receiver_name': receiverName,
      'receiver_id': receiverId,
      'quantity': 1,
      'total_coins': row['coins_spent'] ?? 0,
    });
    _addGiftAnnouncement(
      senderId: senderId,
      senderName: senderName,
      receiverName: receiverName,
      giftName: giftName,
      quantity: 1,
    );
  }

  Future<void> _showRemoteGift(Map<String, dynamic> row) async {
    final transactionId = row['id']?.toString();
    if (transactionId != null && !_seenGiftTransactionIds.add(transactionId)) return;
    if (_seenGiftTransactionIds.length > 500) {
      _seenGiftTransactionIds.remove(_seenGiftTransactionIds.first);
    }
    if (row['sender_id']?.toString() == _myId) return;
    final activeRoomId = _roomId;
    if (activeRoomId != null) unawaited(_loadHostDiamondBalance(activeRoomId));
    try {
      final giftId = (row['zoonl_gift_id'] as num?)?.toInt();
      final gift = giftId == null
          ? null
          : await _supabase.from('zoonl_live_gifts')
              .select('zoonl_gift_name,image_url,preview_url,animation_url,sound_url,broadcast_duration_sec')
              .eq('id', giftId)
              .maybeSingle();
      final sender = await _supabase.from('profiles')
          .select('display_name')
          .eq('id', row['sender_id'])
          .maybeSingle();
      final receiver = await _supabase.from('profiles')
          .select('display_name')
          .eq('id', row['receiver_id'])
          .maybeSingle();
      if (!mounted) return;
      final animationUrl = _resolveGiftAssetUrl(gift?['animation_url']);
      final imageUrl = _resolveGiftAssetUrl(gift?['preview_url'] ?? gift?['image_url']);
      final displayMediaUrl = animationUrl.isNotEmpty ? animationUrl : imageUrl;
      final soundUrl = _resolveGiftAssetUrl(gift?['sound_url']);
      _playGiftSound(soundUrl);
      _setGiftBanner({
        'gift_name': row['zoonl_gift_name'] ?? gift?['zoonl_gift_name'] ?? 'ZOONL LIVE Gift',
        'image_url': imageUrl,
        'media_url': displayMediaUrl,
        'broadcast_duration_sec': gift?['broadcast_duration_sec'],
        'sound_url': soundUrl,
        'sender_name': sender?['display_name'] ?? 'Viewer',
        'receiver_name': receiver?['display_name'] ?? _hostDisplayName,
        'receiver_id': row['receiver_id']?.toString(),
        'quantity': 1,
        'total_coins': row['coins_spent'] ?? 0,
      });
      _addGiftAnnouncement(
        senderId: row['sender_id']?.toString() ?? '',
        senderName: sender?['display_name']?.toString() ?? 'Viewer',
        receiverName: receiver?['display_name']?.toString() ?? _hostDisplayName,
        giftName: (row['zoonl_gift_name'] ?? gift?['zoonl_gift_name'] ?? 'ZOONL LIVE Gift').toString(),
        quantity: 1,
      );
    } catch (error) {
      if (transactionId != null) _seenGiftTransactionIds.remove(transactionId);
      debugPrint('ZOONL_GIFT_EVENT: $error');
    }
  }

  void _addGiftAnnouncement({
    required String senderId,
    required String senderName,
    required String receiverName,
    required String giftName,
    required int quantity,
  }) {
    if (!mounted) return;
    if (senderId.isNotEmpty) unawaited(_loadChatBadge(senderId));
    setState(() {
      _messages.add({
        'sender_id': senderId,
        'name': senderName,
        'message': 'sent $giftName to $receiverName  ×$quantity',
        'badge': 'NONE',
        'tier': 'NONE',
        'chatColor': '',
        'frameMedia': '',
        'level': '1',
        'avatar': '',
        'userLevelSpec': <String, dynamic>{},
      });
    });
  }

  Future<void> _playGiftSound(String url) async {
    if (url.trim().isEmpty) return;
    final previous = _giftAudioPlayer;
    _giftAudioPlayer = null;
    if (previous != null) await previous.dispose();
    final player = AudioPlayer();
    _giftAudioPlayer = player;
    try {
      await player.setUrl(url);
      await player.play();
    } catch (_) {}
  }

  Widget _audioGiftTicker() {
    final gift = _giftBanner ?? <String, dynamic>{};
    final sender = (gift['sender_name'] ?? 'Viewer').toString();
    final receiver = (gift['receiver_name'] ?? 'Host').toString();
    final giftName = (gift['gift_name'] ?? 'Gift').toString();
    final coins = (gift['total_coins'] as num?)?.toInt() ?? 0;
    final media = (gift['media_url'] ?? gift['image_url'] ?? '').toString();
    return IgnorePointer(child: ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: const ui.Color(0xDD38264F),
          border: Border.all(color: const ui.Color(0x99FFE0A0)),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(children: [
          if (media.startsWith('http'))
            Padding(
              padding: const EdgeInsets.only(right: 7),
              child: _LiveGiftMedia(url: media, size: 38),
            )
          else
            const Padding(
              padding: EdgeInsets.only(right: 7),
              child: Icon(Icons.card_giftcard_rounded, color: ui.Color(0xFFFFE39A), size: 24),
            ),
          Expanded(child: Text('$sender sent $giftName to $receiver • $coins coins',
            maxLines: 2, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: ui.Color(0xFFFFE8B5), fontSize: 9,
              fontWeight: FontWeight.w800))),
        ]),
      ),
    ));
  }

  Widget _liveGiftBanner() {
    final gift = _giftBanner ?? <String, dynamic>{};
    final image = (gift['media_url'] ?? gift['image_url'] ?? '').toString().trim();
    final sender = (gift['sender_name'] ?? 'Viewer').toString();
    final receiver = (gift['receiver_name'] ?? 'Host').toString();
    final giftName = (gift['gift_name'] ?? 'ZOONL LIVE Gift').toString();
    final quantity = gift['quantity'] ?? 1;
    final coins = (gift['total_coins'] as num?)?.toInt() ?? 0;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: ui.Color(0x33000000)),
          Center(
            child: Container(
              width: MediaQuery.of(context).size.width * .88,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [ui.Color(0xF0201538), ui.Color(0xF07842A7), ui.Color(0xF0201538)],
                ),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const ui.Color(0xFFFFE39A), width: 2),
                boxShadow: const [
                  BoxShadow(color: ui.Color(0xAA000000), blurRadius: 28, spreadRadius: 5),
                  BoxShadow(color: ui.Color(0x887D4BFF), blurRadius: 34, spreadRadius: 3),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$sender sent a gift to $receiver',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: MediaQuery.of(context).size.width * .70,
                    height: MediaQuery.of(context).size.height * .48,
                    child: image.startsWith('http')
                        ? _LiveGiftMedia(url: image, size: MediaQuery.of(context).size.width * .70)
                        : const Icon(Icons.card_giftcard_rounded, color: ui.Color(0xFFFFE39A), size: 150),
                  ),
                  const SizedBox(height: 10),
                  Text('$giftName  ×$quantity',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: ui.Color(0xFFFFE39A), fontSize: 20, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 5),
                  Text('${_formatCompactGiftCoins(coins)} COINS',
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleHostGuestMute(Map<String, dynamic> seat) async {
    if (!_isHost || seat['id'] == null) return;
    final currentlyMuted = seat['is_host_muted'] == true;
    try {
      await _supabase.rpc('room_host_set_guest_mute', params: <String, dynamic>{
        'p_seat_id': seat['id'],
        'p_muted': !currentlyMuted,
      });
      await _refreshGuestState();
      _showMessage(currentlyMuted ? 'Host mute removed.' : 'Guest microphone muted by host.');
    } catch (error) {
      _showMessage('Host mute failed: ${_readable(error)}');
    }
  }

  Future<void> _toggleMicrophone() async {
    final next = !_microphoneEnabled;
    if (next && _selectedRoomType == 'audio') {
      final ownSeat = _guestSeats.where((seat) =>
        seat['user_id']?.toString() == _myId &&
        (seat['seat_status'] == 'occupied' || seat['seat_status'] == 'muted')).toList();
      if (ownSeat.isNotEmpty && ownSeat.first['is_host_muted'] == true) {
        _showMessage('The host has locked your microphone mute.');
        return;
      }
    }
    try {
      final participant = _lk?.localParticipant;
      if (participant == null) throw StateError('Live audio connection is not ready.');
      await participant.setMicrophoneEnabled(next);
      if (mounted) setState(() => _microphoneEnabled = next);
      if (_selectedRoomType == 'audio' && _roomId != null && _myId != null) {
        final ownSeat = _guestSeats.where((seat) =>
          seat['user_id']?.toString() == _myId &&
          (seat['seat_status'] == 'occupied' || seat['seat_status'] == 'muted')).toList();
        if (ownSeat.isNotEmpty) {
          try {
            await _supabase.rpc('room_set_guest_audio_enabled', params: <String, dynamic>{
              'p_seat_id': ownSeat.first['id'],
              'p_enabled': next,
            });
            await _refreshGuestState();
          } catch (error) {
            _showMessage('Mic changed, but seat mute status could not sync: ${_readable(error)}');
          }
        }
      }
    } catch (error) {
      _showMessage('Microphone control failed: ${_readable(error)}');
    }
  }

  Future<void> _flipLiveCamera() async {
    if (!_isLive || _selectedRoomType != 'video' || (!_isHost && !_isGuest)) return;
    final room = _lk;
    if (room == null) return;
    try {
      final publications = room.localParticipant?.videoTrackPublications ?? const [];
      for (final publication in publications) {
        final track = publication.track;
        if (track is LocalVideoTrack) {
          final next = _frontLiveCamera ? CameraPosition.back : CameraPosition.front;
          await track.setCameraPosition(next);
          if (mounted) setState(() => _frontLiveCamera = !_frontLiveCamera);
          return;
        }
      }
      _showMessage('Active camera track not found.');
    } catch (error) {
      _showMessage('Camera switch failed: ${_readable(error)}');
    }
  }

  Future<void> _toggleCamera() async {
    final next = !_cameraEnabled;
    final room = _lk;
    if (room == null) return;
    try {
      await _setLiveCameraSafely(
        room,
        enabled: next && _guestVideoAllowed,
      );
      if (mounted) setState(() => _cameraEnabled = next);
    } catch (error) {
      _showMessage('Camera control failed: ${_readable(error)}');
    }
  }

  ColorFilter _filterThumbnailEffect(String filter) {
    final tint = switch (filter) {
      'Soft Glow' => const ui.Color(0xFFFFD0B0), 'Vivid' => const ui.Color(0xFFFFC85A),
      'Cinema' => const ui.Color(0xFF6C9FC6), 'Warm' => const ui.Color(0xFFFFA45C),
      'Sunset' => const ui.Color(0xFFFF806B), 'Cool' => const ui.Color(0xFF70BFFF),
      'Ice' => const ui.Color(0xFFB8E6FF), 'Rose' => const ui.Color(0xFFFF78B7),
      'Peach' => const ui.Color(0xFFFFB58D), 'Mint' => const ui.Color(0xFF78D9B2),
      'Lavender' => const ui.Color(0xFFB69AFF), 'Mono' => const ui.Color(0xFFB8BEC8),
      _ => Colors.transparent,
    };
    if (filter == 'Mono') {
      const r = .2126, g = .7152, b = .0722;
      return const ColorFilter.matrix(<double>[r,g,b,0,0,r,g,b,0,0,r,g,b,0,0,0,0,0,1,0]);
    }
    return ColorFilter.mode(tint.withOpacity(.34), BlendMode.softLight);
  }

  Widget _beautySliderRow(String label, double value, ValueChanged<double> onChanged, IconData icon) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Icon(icon, color: const ui.Color(0xFFE6C47A), size: 22),
        const SizedBox(width: 9),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
            Text((value * 100).round().toString() + '%', style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
          Slider(value: value.clamp(0.0, 1.0), onChanged: onChanged, activeColor: const ui.Color(0xFFB65CFF)),
        ])),
      ]),
    );
  }

  Future<void> _openLiveFilterSettings() async {
    final roomId = _roomId;
    final userId = _myId;
    final liveNow = _isLive;
    if (!_isHost || _selectedRoomType != 'video') return;
    if (liveNow && (roomId == null || userId == null)) return;
    var selected = _previewFilter;
    var strength = _filterStrength;
    var smoothing = _beautySmoothing;
    var whitening = _beautyWhitening;
    var glow = _beautyGlow;
    var warmth = _beautyWarmth;
    var lipstick = _beautyLipstick;
    var blush = _beautyBlush;
    var eyeshadow = _beautyEyeshadow;
    var eyeliner = _beautyEyeliner;
    var eyeBrightness = _beautyEyeBrightness;
    var tab = 'Filters';
    var saving = false;
    const tabs = <String>['Beauty', 'Filters', 'Makeup', 'AR'];

    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, backgroundColor: ZoonlTheme.backgroundRaised,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SizedBox(height: MediaQuery.of(context).size.height * .88,
            child: Padding(padding: const EdgeInsets.fromLTRB(15, 12, 15, 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(8)))),
                const SizedBox(height: 12),
                Row(children: [
                  const Icon(Icons.auto_awesome, color: ui.Color(0xFFE6C47A)),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('ZOONL BEAUTY ENGINE', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900))),
                  Switch(value: selected != 'Natural' || smoothing > 0 || whitening > 0 || glow > 0,
                    onChanged: saving ? null : (v) => setSheetState(() {
                      if (!v) { selected='Natural'; strength=0; smoothing=0; whitening=0; glow=0; warmth=0; lipstick=0; blush=0; eyeshadow=0; eyeliner=0; eyeBrightness=0; }
                      else { selected='Natural'; strength=.65; smoothing=.25; whitening=.45; glow=.2; }
                    })),
                ]),
                Container(
                  height: 142,
                  width: double.infinity,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: ZoonlTheme.surface,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: const ui.Color(0x99F0C8FF), width: 1.2),
                  ),
                  child: Stack(fit: StackFit.expand, children: [
                    if (_isLive && _isHost && _activeVideoTrack() != null)
                      // LiveKit already renders the native processed track.
                      // Do not stack a second preview tint on top of it.
                      VideoTrackRenderer(_activeVideoTrack()!)
                    else if (_previewVideoTrack != null)
                      VideoTrackRenderer(_previewVideoTrack!)
                    else
                      const ColoredBox(
                        color: ui.Color(0xFF21152F),
                        child: Center(child: Icon(Icons.face_retouching_natural, color: ui.Color(0xFFE6C47A), size: 48)),
                      ),
                    Positioned(left: 9, bottom: 8, child: DecoratedBox(
                      decoration: BoxDecoration(color: const ui.Color(0xCC70558E), borderRadius: BorderRadius.circular(8)),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        child: Text('PREVIEW • ' + selected.toUpperCase(),
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900))),
                    )),
                  ]),
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 6, children: tabs.map((item) => ChoiceChip(
                  label: Text(item), selected: tab == item, selectedColor: ZoonlTheme.champagne,
                  backgroundColor: const ui.Color(0xFF9A80BE),
                  labelStyle: TextStyle(color: tab == item ? Colors.white : const ui.Color(0xFFF5ECFF)),
                  onSelected: saving ? null : (_) => setSheetState(() => tab = item),
                )).toList()),
                const SizedBox(height: 10),
                Expanded(child: tab == 'Filters'
                  ? Column(children: [
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('TENCENT XMAGIC S1-07 FILTERS • FROM INSTALLED SDK ASSETS',
                          style: TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(height: 8),
                      Expanded(child: GridView.builder(
                      itemCount: _previewFilters.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 9, childAspectRatio: .82),
                      itemBuilder: (context, index) {
                        final filter = _previewFilters[index];
                        final previewTrack = _previewVideoTrack;
                        final tint = switch (filter.toLowerCase()) {
                          'Warm' => const ui.Color(0xFFFFA45C), 'Sunset' => const ui.Color(0xFFFF806B),
                          'Cool' => const ui.Color(0xFF70BFFF), 'Rose' => const ui.Color(0xFFFF78B7),
                          'Peach' => const ui.Color(0xFFFFB58D), 'Mint' => const ui.Color(0xFF78D9B2),
                          'Lavender' => const ui.Color(0xFFB69AFF), 'Ice' => const ui.Color(0xFFB8E6FF),
                          'Vivid' => const ui.Color(0xFFFFC85A), 'Cinema' => const ui.Color(0xFF6C9FC6),
                          'Mono' => const ui.Color(0xFFB8BEC8), _ => const ui.Color(0xFFE6C47A),
                        };
                        final active = selected == filter;
                        return InkWell(
                          onTap: saving ? null : () => setSheetState(() => selected = filter),
                          borderRadius: BorderRadius.circular(13),
                          child: Container(
                            decoration: BoxDecoration(color: const ui.Color(0xFF21152F), borderRadius: BorderRadius.circular(13),
                              border: Border.all(color: active ? const ui.Color(0xFFE6C47A) : Colors.white24, width: active ? 2 : 1)),
                            child: Column(children: [
                              Expanded(child: ClipRRect(borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
                                child: Stack(fit: StackFit.expand, children: [
                                  if (previewTrack != null)
                                    VideoTrackRenderer(previewTrack)
                                  else
                                    DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [tint, const ui.Color(0xFFA28AC6), const ui.Color(0xFF6A9CAD)])),
                                      child: const Center(child: Icon(Icons.face_retouching_natural, color: Colors.white, size: 32))),
                                  if (active) const Positioned(right: 5, top: 5, child: CircleAvatar(radius: 10, backgroundColor: ui.Color(0xFFE6C47A), child: Icon(Icons.check, size: 13, color: ui.Color(0xFF50366F)))),
                                ]))),
                              Padding(padding: const EdgeInsets.all(6), child: Text(filter, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: active ? const ui.Color(0xFFFFD98B) : Colors.white, fontSize: 10, fontWeight: FontWeight.w800))),
                            ]),
                          ),
                        );
                      },
                    ))])
                  : tab == 'Beauty'
                    ? ListView(children: [
                        _beautySliderRow('Skin Smoothing', smoothing, (v) => setSheetState(() => smoothing=v), Icons.face_retouching_natural),
                        _beautySliderRow('Skin Whitening', whitening, (v) => setSheetState(() => whitening=v), Icons.wb_sunny_outlined),
                        _beautySliderRow('Skin Glow', glow, (v) => setSheetState(() => glow=v), Icons.water_drop),
                        _beautySliderRow('Warm / Cool', (warmth+1)/2, (v) => setSheetState(() => warmth=v*2-1), Icons.thermostat),
                        _beautySliderRow('Filter Intensity', strength, (v) => setSheetState(() => strength=v), Icons.palette),
                        const Text('Skin smoothing, whitening, glow, warmth and the selected Tencent Xmagic LUT are processed by the native camera engine.',
                          style: TextStyle(color: Colors.white54, fontSize: 11)),
                      ])
                    : tab == 'Makeup'
                      ? ListView(children: [
                          _beautySliderRow('Lipstick', lipstick, (v) => setSheetState(() => lipstick = v), Icons.brush),
                          _beautySliderRow('Blush', blush, (v) => setSheetState(() => blush = v), Icons.face_3),
                          _beautySliderRow('Eyeshadow', eyeshadow, (v) => setSheetState(() => eyeshadow = v), Icons.remove_red_eye),
                          _beautySliderRow('Eyeliner', eyeliner, (v) => setSheetState(() => eyeliner = v), Icons.visibility),
                          _beautySliderRow('Eye Brightness', eyeBrightness, (v) => setSheetState(() => eyeBrightness = v), Icons.light_mode),
                          const Text('These makeup layers follow the detected face landmarks and are rendered into the outgoing camera frames.',
                            style: TextStyle(color: Colors.white54, fontSize: 11)),
                        ])
                      : Center(child: Container(width: double.infinity, padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(color: const ui.Color(0xFF21152F), borderRadius: BorderRadius.circular(18), border: Border.all(color: const ui.Color(0x66A45BFF))),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.face_3, color: ui.Color(0xFFE6C47A), size: 40),
                            const SizedBox(height: 8),
                            const Text('FACE-TRACKED ACCESSORIES',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                            const SizedBox(height: 8),
                            const Text('The face landmark stream is active. Accessory assets and background segmentation are not enabled in this build.',
                              textAlign: TextAlign.center, style: TextStyle(color: Colors.white60, fontSize: 11)),
                          ])))),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(onPressed: saving ? null : () => setSheetState(() {
                    selected='Natural'; strength=.35; smoothing=.15; whitening=.45; glow=.15; warmth=0;
                    lipstick=0; blush=0; eyeshadow=0; eyeliner=0; eyeBrightness=0;
                  }), icon: const Icon(Icons.refresh), label: const Text('RESET'))),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton.icon(
                    onPressed: saving ? null : () async {
                      setSheetState(() => saving=true);
                      try {
                        if (liveNow) {
                          final updated = await _supabase.from('live_rooms').update({
                            'video_filter_code': selected, 'video_filter_strength': strength,
                          }).eq('id', roomId!).eq('owner_id', userId!).select('id').maybeSingle();
                          if (updated == null) throw StateError('Room filter could not be saved. Check live-room update permission.');
                        }
                        if (mounted) setState(() {
                          _previewFilter=selected; _filterStrength=strength; _beautySmoothing=smoothing;
                          _beautyWhitening=whitening; _beautyGlow=glow; _beautyWarmth=warmth;
                    _beautyLipstick=lipstick; _beautyBlush=blush; _beautyEyeshadow=eyeshadow;
                    _beautyEyeliner=eyeliner; _beautyEyeBrightness=eyeBrightness; _filterConfirmed=true;
                        });
                        if (liveNow) {
                          await _updateLiveBeautyProcessor(look: selected, strength: strength);
                        } else {
                          final previewProcessor = _previewBeautyProcessor;
                          if (previewProcessor != null && previewProcessor.hasActiveProcessedTrack) {
                            await previewProcessor.update(
                              look: selected == 'Natural' ? 'natural' : (_previewFilterIdsByName[selected] ?? ''), intensity: strength, smoothing: smoothing,
                              whitening: whitening, glow: glow, warmth: warmth,
                              lipstick: lipstick, blush: blush, eyeshadow: eyeshadow,
                              eyeliner: eyeliner, eyeBrightness: eyeBrightness,
                            );
                          }
                        }
                        if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                        _showMessage(liveNow ? 'Beauty settings applied to live camera.' : 'Beauty settings saved for your next live.');
                      } catch (error) {
                        setSheetState(() => saving=false);
                        _showMessage('Beauty update failed: ' + _readable(error));
                      }
                    },
                    icon: const Icon(Icons.check), label: Text(saving ? 'APPLYING…' : 'APPLY'))),
                ]),
              ]),
            )),
        ),
      ),
    );
  }

  String _readable(Object error) {
    if (error is PostgrestException) return error.message;
    if (error is AuthException) return error.message;
    if (error is FunctionException) {
      return 'server error (${error.status}) ${error.details ?? ''}';
    }
    return error.toString();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final lower = message.toLowerCase();
    final isError = lower.contains('failed') || lower.contains('error') ||
        lower.contains('could not') || lower.contains('not available') ||
        lower.contains('not found') || lower.contains('required') ||
        lower.contains('नहीं') || lower.contains('पहले login');
    final isSuccess = lower.contains('success') || lower.contains('sent') ||
        lower.contains('unmuted') || lower.contains('completed') ||
        lower.contains('सफल');
    final background = isError
        ? const ui.Color(0xFFB42332)
        : isSuccess
            ? const ui.Color(0xFF176B4A)
            : const ui.Color(0xFF244B72);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        backgroundColor: background,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ));
  }

  Widget _imageControl({
    required String label,
    required String assetPath,
    required VoidCallback onTap,
    double size = 44,
  }) {
    final baseUrl = _supabase.storage.from('zoonl-live-cosmetics').getPublicUrl(assetPath);
    final url = '$baseUrl?v=20261217';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            width: size,
            height: size,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: const ui.Color(0x553B2858),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const ui.Color(0x99E6D1FF), width: 1),
              boxShadow: const [
                BoxShadow(color: ui.Color(0x447D5BA8), blurRadius: 10, offset: Offset(0, 3)),
              ],
            ),
            child: Image.network(url, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard, color: ui.Color(0xFF7D5CA8), size: 30)),
          ),
        ),
        const SizedBox(height: 5),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _control({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    ui.Color color = const ui.Color(0xFF8B62B8),
  }) {
    return Column(
      children: [
        IconButton(
          onPressed: onTap,
          icon: Icon(icon, color: Colors.white),
          style: IconButton.styleFrom(
            backgroundColor: color.withOpacity(.52),
            fixedSize: const Size(42, 42),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
              side: const BorderSide(color: ui.Color(0x99E6D1FF), width: 1),
            ),
          ),
        ),        const SizedBox(height: 5),
        Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }

  @override
  void dispose() {
    unawaited(const MethodChannel('zoonl_beauty_native').invokeMethod<void>(
      'keepScreenOn', <String, Object?>{'enabled': false},
    ).catchError((_) {}));
    _liveSessionHeartbeatTimer?.cancel();
    _liveSessionHeartbeatTimer = null;
    // Widget disposal is not an explicit "End Live" action.
    // The room is marked offline only by _endLive().
    _liveKitReconnectTimer?.cancel();
    _realtimeRecoveryTimer?.cancel();
    unawaited(_closeChannel());
    final pkInviteChannel = _pkInviteChannel;
    _pkInviteChannel = null;
    if (pkInviteChannel != null) unawaited(_supabase.removeChannel(pkInviteChannel).then<void>((_) {}));
    unawaited(_disconnectLiveKit());

    _guestPoller?.cancel();
    for (final timer in _seatEmojiTimers.values) {
      timer.cancel();
    }
    _seatEmojiTimers.clear();
    _chatSvipRefreshTimer?.cancel();
    _giftBannerTimer?.cancel();
    _seatGiftOverlayTimer?.cancel();
    final giftAudio = _giftAudioPlayer;
    _giftAudioPlayer = null;
    if (giftAudio != null) unawaited(giftAudio.dispose());
    final roomMusic = _roomMusicPlayer;
    _roomMusicPlayer = null;
    if (roomMusic != null) unawaited(roomMusic.dispose());
    if (_isGuest && _guestSeatId != null) {
      unawaited(_supabase.rpc(
        'room_leave_guest_seat',
        params: <String, dynamic>{'p_seat_id': _guestSeatId},
      ).then((_) {}).catchError((_) {}));
    }
    unawaited(_disposePreviewCamera());
    _titleController.dispose();
    _messageController.dispose();
    _liveChatFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget body;

    if (_isLive) {
      body = _buildLiveRoom();
    } else if (_isHost) {
      body = _buildStartScreen();
    } else {
      body = const Center(
        child: SizedBox(width: 180, child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('JOINING LIVE', style: TextStyle(color: ui.Color(0xFFB9AEFF), fontWeight: FontWeight.w900, letterSpacing: 1.4)),
            SizedBox(height: 12),
            LinearProgressIndicator(minHeight: 2, color: ui.Color(0xFFB9AEFF)),
          ],
        )),
      );
    }

    return PopScope<void>(
      canPop: !_isLive,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isLive) {
          _showMessage('Use the Leave or End Live control to exit this room safely.');
        }
      },
      child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: _isLive ? null : AppBar(
        backgroundColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'ZOONL LIVE ROOM',
          style: TextStyle(
            color: ui.Color(0xFFB9AEFF),
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: _isLive ? Stack(
          children: [
            Positioned.fill(child: body),
            if (_liveKitReconnecting)
              Positioned(
                top: 10, left: 14, right: 14,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: const ui.Color(0xEDE9F2FF),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const ui.Color(0xFF9C7BE8)),
                        boxShadow: const [BoxShadow(color: ui.Color(0x337B5CC7), blurRadius: 12)],
                      ),
                      child: const Row(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(width: 13, height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2, color: ui.Color(0xFF7651B5))),
                        SizedBox(width: 8),
                        Text('Restoring live connection…',
                          style: TextStyle(color: ui.Color(0xFF493568), fontSize: 11, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
                ),
              ),
            if (_entryBannerName != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('entry-$_entryBannerName-$_entryBannerEffect'),
                    tween: Tween<double>(begin: -1.35, end: 1.35),
                    duration: const Duration(milliseconds: 3900),
                    curve: Curves.easeInOutCubic,
                    builder: (context, travel, child) => Align(
                      alignment: Alignment(travel, 0.08),
                      child: child,
                    ),
                    child: SizedBox(
                      width: MediaQuery.of(context).size.width * .82,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [ui.Color(0xEE7B5AA2), ui.Color(0xF09A6FAD), ui.Color(0xEE548CA0)],
                            ),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: const ui.Color(0xFFFFD98B), width: 1.5),
                            boxShadow: const [
                              BoxShadow(color: ui.Color(0x88D8A84E), blurRadius: 30, spreadRadius: 4),
                              BoxShadow(color: ui.Color(0x667B55A8), blurRadius: 24, offset: Offset(0, 12)),
                            ],
                          ),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            if ((_entryBannerMedia ?? '').startsWith('https://'))
                              ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: _LiveGiftMedia(url: _entryBannerMedia!, size: 118),
                              )
                            else
                              Text(switch (_entryBannerMedia) {
                                'ENTRY_HORSE_GOLD' => '🐎',
                                'ENTRY_ELEPHANT_ROYAL' => '🐘',
                                'ENTRY_LION_ROYAL' => '🦁',
                                'ENTRY_BUTTERFLY_GLOW' => '🦋',
                                'ENTRY_FALCON_SKY' => '🦅',
                                'ENTRY_DEER_FOREST' => '🦌',
                                'ENTRY_WOLF_SHADOW' => '🐺',
                                'ENTRY_DRAGON_EMBER' => '🐉',
                                'ENTRY_PHOENIX_FIRE' => '🔥',
                                'ENTRY_UNICORN_DIAMOND' => '🦄',
                                'ENTRY_PEACOCK_ROYAL' => '🦚',
                                'ENTRY_TIGER_EMPEROR' => '🐅',
                                _ => '👑',
                              }, style: const TextStyle(fontSize: 82, height: 1.1)),
                            const SizedBox(height: 8),
                            Text((_entryBannerName ?? 'Member').toUpperCase(),
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                            const SizedBox(height: 4),
                            Text((_entryBannerEffect ?? 'Standard Entry').toUpperCase(),
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: ui.Color(0xFFFFE3A0), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
                            const SizedBox(height: 3),
                            const Text('HAS ENTERED THE ROOM', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        ) : SafeArea(child: body),
      ),
    );
  }


  Widget _buildCameraPreviewPanel() {
    final previewTrack = _previewVideoTrack;
    return Container(
      height: 330,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const ui.Color(0xFF1B2844),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: ZoonlTheme.champagne),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (previewTrack != null)
            VideoTrackRenderer(previewTrack)
          else
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_previewLoading ? Icons.camera : Icons.no_photography,
                      size: 58, color: const ui.Color(0xFFB9AEFF)),
                  const SizedBox(height: 10),
                  Text(
                    _previewError ?? (_previewLoading ? 'Opening camera...' : 'Camera preview unavailable'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  if (!_previewLoading)
                    TextButton(
                      onPressed: _initializePreviewCamera,
                      child: const Text('Retry camera'),
                    ),
                ],
              ),
            ),
          Positioned(
            top: 12,
            left: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: const ui.Color(0xCC70558E),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text('PRE-LIVE PREVIEW',
                  style: TextStyle(color: Colors.white, fontSize: 11)),
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: IconButton.filled(
              onPressed: _previewLoading ? null : _flipPreviewCamera,
              style: IconButton.styleFrom(
                backgroundColor: const ui.Color(0xFF26AFC0),
                foregroundColor: Colors.white,
                fixedSize: const Size(42, 42),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: ui.Color(0xFFB8F0EC), width: 1),
                ),
              ),
              icon: const Icon(Icons.flip_camera_android),
              tooltip: 'Switch camera',
            ),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Text('Filter: $_previewFilter',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildStartScreen() {
    final previewTrack = _previewVideoTrack;
    return LayoutBuilder(builder: (context, constraints) => Stack(
      fit: StackFit.expand,
      children: [
        if (_selectedRoomType == 'video' && previewTrack != null)
          SizedBox.expand(child: VideoTrackRenderer(previewTrack))
        else if (_selectedRoomType == 'audio')
          _AudioRoomThemeBackdrop(
            themeCode: _audioThemeCode,
            child: const Center(child: Icon(Icons.graphic_eq, size: 112, color: Colors.white70)),
          )
        else
          const ColoredBox(color: ui.Color(0xFF080808)),
        const Positioned.fill(child: IgnorePointer(child: DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [ui.Color(0x887C5D9D), Colors.transparent, ui.Color(0xEE57416F)],
            stops: [0, .38, 1]))))),
        Positioned(
          top: MediaQuery.of(context).padding.top + 8,
          left: 14,
          right: 14,
          child: Row(children: [
            _startGlass(child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.wifi_tethering, color: Colors.white, size: 19),
              const SizedBox(width: 9),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('ZOONL BROADCAST STUDIO', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: .8)),
                Text('${widget.userName}  •  ID ${widget.userId}', style: const TextStyle(color: Colors.white70, fontSize: 10)),
              ]),
            ])),
            const Spacer(),
            if (_selectedRoomType == 'video')
              IconButton.filled(
                tooltip: _showPreliveFilters ? 'Hide filters' : 'Open filters',
                onPressed: _busy ? null : () => setState(() => _showPreliveFilters = !_showPreliveFilters),
                style: IconButton.styleFrom(
                  backgroundColor: const ui.Color(0xDD8A67B8),
                  foregroundColor: Colors.white,
                  fixedSize: const Size(42, 42),
                  side: const BorderSide(color: ui.Color(0xFFFFD98A), width: 1.2),
                ),
                icon: const Icon(Icons.face_retouching_natural, size: 21),
              ),
            IconButton.filled(
              onPressed: _previewLoading ? null : _flipPreviewCamera,
              style: IconButton.styleFrom(
                backgroundColor: const ui.Color(0xFF26AFC0),
                foregroundColor: Colors.white,
                fixedSize: const Size(42, 42),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: ui.Color(0xFFB8F0EC), width: 1),
                ),
              ),
              icon: const Icon(Icons.flip_camera_android),
            ),
          ]),
        ),
        if (_selectedRoomType == 'video' && previewTrack == null)
          Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.camera_alt_outlined, size: 52, color: Colors.white),
            const SizedBox(height: 10),
            Text(_previewError ?? (_previewLoading ? 'Camera opening…' : 'Camera preview unavailable'),
              style: const TextStyle(color: Colors.white70)),
            if (!_previewLoading) TextButton(onPressed: _initializePreviewCamera, child: const Text('RETRY CAMERA')),
          ])),
        Positioned(
          left: 10, right: 10, bottom: 10,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight * (_showPreliveFilters ? .64 : .46)),
            child: _startGlass(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: SingleChildScrollView(child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Expanded(child: Text('GO LIVE SETUP', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1.1, fontSize: 12))),
                    Text('PREVIEW', style: TextStyle(color: Colors.white.withOpacity(.72), fontSize: 9, fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 9),
                  Row(children: [
                    Expanded(child: _startModeButton('VIDEO LIVE', _selectedRoomType == 'video', () {
                      setState(() => _selectedRoomType = 'video');
                      unawaited(_loadLastRoomPoster());
                      unawaited(_initializePreviewCamera());
                    })),
                    const SizedBox(width: 8),
                    Expanded(child: _startModeButton('AUDIO LIVE', _selectedRoomType == 'audio', () {
                      setState(() => _selectedRoomType = 'audio');
                      unawaited(_disposePreviewCamera());
                    })),
                  ]),
                  if (_selectedRoomType == 'video') ...[
                    const SizedBox(height: 10),
                    if (_showPreliveFilters) ...[
                    Row(children: [
                      const Expanded(child: Text('FILTER LOOK', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800))),
                      IconButton.filledTonal(
                        tooltip: _preliveFilterEnabled ? 'Turn filter off' : 'Turn filter on',
                        visualDensity: VisualDensity.compact,
                        onPressed: _busy ? null : () async {
                          final enabled = !_preliveFilterEnabled;
                          setState(() => _preliveFilterEnabled = enabled);
                          await _updateLiveBeautyProcessor(
                            look: enabled ? _previewFilter : 'Natural',
                            strength: enabled ? _filterStrength : 0.0,
                          );
                        },
                        icon: Icon(_preliveFilterEnabled ? Icons.visibility : Icons.visibility_off, size: 17),
                        style: IconButton.styleFrom(
                          backgroundColor: const ui.Color(0xFFE7D5FF),
                          foregroundColor: const ui.Color(0xFF5C3B85),
                          fixedSize: const Size(36, 36),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 82,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _previewFilters.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final filter = _previewFilters[index];
                          final active = _previewFilter == filter;
                          final tint = switch (filter) {
                            'Warm' => const ui.Color(0xFFFFA45C), 'Sunset' => const ui.Color(0xFFFF806B),
                            'Cool' => const ui.Color(0xFF70BFFF), 'Rose' => const ui.Color(0xFFFF78B7),
                            'Peach' => const ui.Color(0xFFFFB58D), 'Mint' => const ui.Color(0xFF78D9B2),
                            'Lavender' => const ui.Color(0xFFB69AFF), 'Ice' => const ui.Color(0xFFB8E6FF),
                            'Vivid' => const ui.Color(0xFFFFC85A), 'Cinema' => const ui.Color(0xFF6C9FC6),
                            'Mono' => const ui.Color(0xFFB8BEC8), _ => const ui.Color(0xFFE6C47A),
                          };
                          return InkWell(
                            onTap: _busy ? null : () async {
                              final enabled = filter != 'Natural';
                              setState(() {
                                _previewFilter = filter;
                                _preliveFilterEnabled = enabled;
                                _filterConfirmed = true;
                              });
                              await _updateLiveBeautyProcessor(
                                look: enabled ? filter : 'Natural',
                                strength: enabled ? _filterStrength : 0.0,
                              );
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 76,
                              decoration: BoxDecoration(
                                color: const ui.Color(0xCC21152F),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: active ? const ui.Color(0xFFE6C47A) : Colors.white24, width: active ? 2 : 1),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(children: [
                                Expanded(child: ClipRect(child: Stack(fit: StackFit.expand, children: [
                                  if (previewTrack != null)
                                    VideoTrackRenderer(previewTrack)
                                  else
                                    ColoredBox(color: tint.withOpacity(.45), child: const Icon(Icons.face, color: Colors.white, size: 28)),
                                  if (active) const Positioned(right: 3, top: 3, child: Icon(Icons.check_circle, color: ui.Color(0xFFE6C47A), size: 15)),
                                ]))),
                                Padding(padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                                  child: Text(filter, maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: active ? const ui.Color(0xFFFFD98B) : Colors.white, fontSize: 9, fontWeight: FontWeight.w800))),
                              ]),
                            ),
                          );
                        },
                      ),
                    ),
                    Row(children: [
                      const Text('Strength', style: TextStyle(color: Colors.white70, fontSize: 10)),
                      Expanded(child: Slider(
                        value: _filterStrength,
                        onChanged: _busy ? null : (v) {
                          setState(() => _filterStrength = v);
                          unawaited(_updateLiveBeautyProcessor(
                            look: _preliveFilterEnabled ? _previewFilter : 'Natural',
                            strength: _preliveFilterEnabled ? v : 0.0,
                          ));
                        },
                      )),
                      Text('${(_filterStrength * 100).round()}%', style: const TextStyle(color: Colors.white, fontSize: 10)),
                    ]),
                    const Text('Preview shows the selected colour look. Face smoothing and whitening are processed on the outgoing LiveKit camera after GO LIVE.',
                      style: TextStyle(color: Colors.white70, fontSize: 9)),
                    ],
                  ] else
                    Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                      onPressed: _busy ? null : _openAudioThemePicker,
                      icon: const Icon(Icons.wallpaper, color: Colors.white),
                      label: const Text('ROOM BACKGROUND', style: TextStyle(color: Colors.white)),
                    )),
                  const SizedBox(height: 8),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const ui.Color(0xAA171126),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const ui.Color(0x88A45BFF)),
                    ),
                    child: Row(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 76,
                          height: 68,
                          child: _roomPosterFile != null
                              ? Image.file(File(_roomPosterFile!.path), fit: BoxFit.cover)
                              : (_roomPosterUrl ?? '').isNotEmpty
                                  ? Image.network(_roomPosterUrl!, fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const ColoredBox(
                                        color: ui.Color(0xFF2B1B40),
                                        child: Icon(Icons.wallpaper, color: ui.Color(0xFFE6C47A), size: 30),
                                      ))
                                  : const ColoredBox(
                                      color: ui.Color(0xFF2B1B40),
                                      child: Icon(Icons.add_photo_alternate_outlined, color: ui.Color(0xFFE6C47A), size: 30),                                    ),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('LIVE ROOM POSTER', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                        const SizedBox(height: 4),
                        Text(_roomPosterFile != null || (_roomPosterUrl ?? '').isNotEmpty
                            ? 'Poster ready • shown on Live cards'
                            : 'Choose the cover image viewers will see',
                          style: const TextStyle(color: Colors.white70, fontSize: 10)),
                        const SizedBox(height: 5),
                        TextButton.icon(
                          onPressed: _busy || _posterUploading ? null : _pickRoomPoster,
                          icon: Icon(_roomPosterFile != null || (_roomPosterUrl ?? '').isNotEmpty ? Icons.edit : Icons.upload),
                          label: Text(_posterUploading ? 'UPLOADING…' :
                              (_roomPosterFile != null || (_roomPosterUrl ?? '').isNotEmpty ? 'CHANGE POSTER' : 'ADD POSTER')),
                          style: TextButton.styleFrom(foregroundColor: const ui.Color(0xFFE6C47A), padding: EdgeInsets.zero),
                        ),
                      ])),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _titleController,
                    maxLength: 60,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Broadcast title',
                      hintStyle: const TextStyle(color: Colors.white60),
                      counterText: '',
                      filled: true,
                      fillColor: const ui.Color(0x44000000),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: ui.Color(0x66FFFFFF))),                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: ui.Color(0x44FFFFFF))),
                    ),
                  ),
                  SwitchListTile(
                    dense: true, contentPadding: EdgeInsets.zero,
                    title: const Text('Private room', style: TextStyle(color: Colors.white, fontSize: 12)),
                    subtitle: Text(_canUsePrivateRooms ? 'Invite-only access' : 'Unlocks at Level 10', style: const TextStyle(color: Colors.white60, fontSize: 10)),
                    value: _privateRoom,
                    onChanged: _busy || !_canUsePrivateRooms ? null : (v) => setState(() { _privateRoom = v; if (v) _lockedRoom = true; }),
                  ),
                  SwitchListTile(
                    dense: true, contentPadding: EdgeInsets.zero,
                    title: const Text('Lock room', style: TextStyle(color: Colors.white, fontSize: 12)),
                    value: _lockedRoom,
                    onChanged: _busy || !_canUsePrivateRooms ? null : (v) => setState(() => _lockedRoom = v),
                  ),
                  Row(children: [
                    IconButton.filled(
                      onPressed: _toggleMicrophone,
                      style: IconButton.styleFrom(backgroundColor: const ui.Color(0x66FFFFFF), foregroundColor: Colors.white),
                      icon: Icon(_microphoneEnabled ? Icons.mic : Icons.mic_off),
                    ),
                    Expanded(child: Text(_microphoneEnabled ? 'Microphone on' : 'Microphone muted', style: const TextStyle(color: Colors.white70, fontSize: 11))),
                    SizedBox(
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: _busy || (_selectedRoomType == 'video' && _previewVideoTrack == null) ? null : _startLive,
                        icon: _busy ? const SizedBox(width: 16, height: 16, child: ZoonlBrandLoader(strokeWidth: 2)) : const Icon(Icons.wifi_tethering),
                        label: Text(_busy ? 'CONNECTING' : 'GO LIVE'),
                        style: ElevatedButton.styleFrom(backgroundColor: const ui.Color(0xFFE8D8FF), foregroundColor: const ui.Color(0xFF563D78)),
                      ),
                    ),
                  ]),
                ],
              )),
            ),
          ),
        ),
      ],
    ));
  }

  Widget _startGlass({required Widget child, EdgeInsets padding = const EdgeInsets.all(10)}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: const ui.Color(0xCC70558E),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const ui.Color(0x66FFFFFF)),
            boxShadow: const [BoxShadow(color: ui.Color(0x557B55A8), blurRadius: 24, offset: Offset(0, 8))],
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _startModeButton(String label, bool selected, VoidCallback onTap) {
    return InkWell(
      onTap: _busy ? null : onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: selected ? const ui.Color(0xFFFFE6C4) : const ui.Color(0x55FFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const ui.Color(0x66FFFFFF)),
        ),
        child: Center(child: Text(label, style: TextStyle(color: const ui.Color(0xFF50366F), fontSize: 10, fontWeight: FontWeight.w900))),
      ),
    );
  }

  Widget _videoLayer() {
    final track = _activeVideoTrack();

    if (track != null) {
      // LiveKit publishes the native-processed camera frames. Do not apply a
      // second display-only LUT here, otherwise viewers see a doubled filter.
      return SizedBox.expand(child: VideoTrackRenderer(track, fit: VideoViewFit.cover));
    }

    final poster = (_roomPosterUrl ?? '').trim();
    if (poster.startsWith('http')) {
      return Image.network(
        poster,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _livePosterFallback(),
      );
    }
    return _livePosterFallback();
  }

  Widget _livePosterFallback() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ui.Color(0xFFBDA5E2), ui.Color(0xFF8BC9D8), ui.Color(0xFFE8B7D4)],
        ),
      ),
      child: const Center(
        child: Icon(Icons.videocam_rounded, size: 88, color: ui.Color(0xFF5D477C)),
      ),
    );
  }

  void _openLiveChatComposer() {
    if (!_chatComposerOpen) setState(() => _chatComposerOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _liveChatFocus.requestFocus();
    });
  }

  Widget _chatFolderControl() {
    if (!_chatComposerOpen) {
      return _imageControl(
        label: 'Chat',
        assetPath: '3D home design all folder/1797492675183.png',
        size: 40,
        onTap: _openLiveChatComposer,
      );
    }
    return Container(
      width: 174,
      height: 46,
      padding: const EdgeInsets.only(left: 10, right: 3),
      decoration: BoxDecoration(
        color: const ui.Color(0x553B2858),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const ui.Color(0x99E6D1FF), width: 1),
        boxShadow: const [BoxShadow(color: ui.Color(0x447D5BA8), blurRadius: 10)],
      ),
      child: Row(children: [
        Expanded(child: TextField(
          controller: _messageController,
          focusNode: _liveChatFocus,
          autofocus: true,
          maxLength: 300,
          style: const TextStyle(color: Colors.white, fontSize: 12),
          cursorColor: const ui.Color(0xFF68E1D5),
          decoration: const InputDecoration(
            hintText: 'Message...',
            hintStyle: TextStyle(color: ui.Color(0xFFDDCFEE), fontSize: 11),
            counterText: '',
            isDense: true,
            filled: true,
            fillColor: ui.Color(0xFF21172F),
            border: InputBorder.none,
          ),
          onSubmitted: (_) => _sendMessage(),
        )),
        IconButton(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 30, height: 34),
          padding: EdgeInsets.zero,
          onPressed: _sendMessage,
          icon: const Icon(Icons.send_rounded, size: 17, color: ui.Color(0xFFFFD36A)),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 26, height: 34),
          padding: EdgeInsets.zero,
          onPressed: () {
            _liveChatFocus.unfocus();
            setState(() => _chatComposerOpen = false);
          },
          icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white70),
        ),
      ]),
    );
  }

  Widget _buildLiveRoom() {
    final safeBottom = MediaQuery.of(context).padding.bottom;

    return Stack(fit: StackFit.expand, children: [
      Positioned.fill(
        child: _selectedRoomType == 'audio'
            ? ColoredBox(
                color: const ui.Color(0xFF5A4779),
                child: _AudioRoomThemeBackdrop(
                  themeCode: _audioThemeCode,
                  child: const Center(child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.headphones, size: 92, color: Colors.white),
                      SizedBox(height: 10),
                      Text('AUDIO LIVE', style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
                    ],
                  )),
                ),
              )
            : _videoLayer(),
      ),
      // Keep the host profile and live viewer count visible above the video.
      const Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  ui.Color(0x227A5A9B),
                  Colors.transparent,
                  ui.Color(0x3350386E),
                ],
                stops: [0, .48, 1],
              ),
            ),
          ),
        ),
      ),
      if (_selectedRoomType == 'audio')
        Positioned(left: 8, right: 8, top: MediaQuery.of(context).padding.top + 68, child: _audioSeatStage()),
      Positioned(
        left: 12,
        top: MediaQuery.of(context).padding.top + 2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _hostIdentityGlass(),
            _hostStarStrip(),
          ],
        ),
      ),
      Positioned(
        right: 12,
        top: MediaQuery.of(context).padding.top + 10,
        child: _viewerPreviewStrip(
          _isHost
              ? (_lk?.remoteParticipants.length ?? 0)
              : math.max(0, (_lk?.remoteParticipants.length ?? 0) - 1),
        ),
      ),
      if (_selectedRoomType == 'video' && ((_isHost && _guestSeats.any((seat) => seat['seat_status'] == 'occupied')) || _isGuest))
        Positioned(right: 12, top: 145, child: _guestMiniOverlay()),
      if (_giftBanner != null && _selectedRoomType == 'audio')
        Positioned(left: 12, right: 12, top: 90, child: _audioGiftTicker()),
      if (_giftBanner != null && _selectedRoomType != 'audio')
        Positioned.fill(child: _liveGiftBanner()),
      if (_chatEnabled && _messages.isNotEmpty)
        Positioned(
          left: 12,
          right: 12,
          bottom: 58 + safeBottom,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: _selectedRoomType == 'audio' ? 260 : 320),
            child: ListView.builder(
              reverse: true,
              shrinkWrap: true,
              itemCount: _messages.length.clamp(0, 4),
              itemBuilder: (context, index) {
                final item = _messages[_messages.length - 1 - index];
                final senderId = item['sender_id'] ?? '';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: GestureDetector(
                    onLongPress: _canModerateChat && senderId.isNotEmpty && senderId != _myId
                        ? () => _moderateChatUser(senderId) : null,
                    child: _buildChatLine(item),
                  ),
                );
              },
            ),
          ),
        ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(7, 3, 7, 3),
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: (_isHost ? _hostControls() : _viewerControls())
                      .map((control) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: control,
                      )).toList(),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  Future<void> _configureAudioSeats({int? capacity, bool? partnerEnabled}) async {
    final roomId = _roomId;
    if (!_isHost || roomId == null) return;
    final nextCapacity = capacity ?? _audioSeatCapacity;
    final nextPartner = partnerEnabled ?? _audioPartnerSeatsEnabled;
    try {
      await _supabase.rpc('room_set_audio_layout', params: <String, dynamic>{
        'p_room_id': roomId,
        'p_capacity': nextCapacity,
        'p_partner_enabled': nextPartner,
      });
      if (!mounted) return;
      setState(() {
        _audioSeatCapacity = nextCapacity;
        _audioPartnerSeatsEnabled = nextPartner;
      });
      await _refreshGuestState();
    } catch (error) {
      final message = _readable(error);
      _showMessage(message.contains('CAPACITY_REDUCTION_HAS_OCCUPIED_SEATS')
          ? 'First remove guests from seats that will be hidden.'
          : message.contains('PARTNER_SEATS_OCCUPIED')
              ? 'Remove both partner-seat guests before turning these seats off.'
              : 'Audio seat layout could not be updated: $message');
    }
  }

  Future<void> _moveHostToAudioSeat(int seatNumber) async {
    final roomId = _roomId;
    if (!_isHost || roomId == null) return;
    try {
      await _supabase.rpc('room_host_move_audio_seat', params: <String, dynamic>{
        'p_room_id': roomId,
        'p_seat_number': seatNumber,
      });
      await _refreshGuestState();
      _showMessage('Host moved to seat $seatNumber.');
    } catch (error) {
      _showMessage('Could not move host seat: ${_readable(error)}');
    }
  }

  Future<void> _removeAudioGuest(Map<String, dynamic> seat) async {
    if (!_isHost || seat['user_id'] == null || seat['user_id']?.toString() == _roomOwnerId) return;
    final name = (seat['display_name'] ?? 'this guest').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const ui.Color(0xFF302044),
        title: const Text('Remove guest from seat?', style: TextStyle(color: Colors.white)),
        content: Text('Remove $name from this Audio Room seat?',
            style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('CANCEL')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              child: const Text('REMOVE')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _supabase.rpc('room_remove_guest',
          params: <String, dynamic>{'p_seat_id': seat['id']});
      await _refreshGuestState();
      _showMessage('Guest removed from the seat.');
    } catch (error) {
      _showMessage('Could not remove guest: ${_readable(error)}');
    }
  }

  Future<void> _showAudioSeatLayoutPicker() async {
    if (!_isHost) return;
    var capacity = _audioSeatCapacity;
    var partner = _audioPartnerSeatsEnabled;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const ui.Color(0xFF302044),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('AUDIO SEAT LAYOUT', style: TextStyle(color: ui.Color(0xFFD7C5FF),
                  fontWeight: FontWeight.w900, letterSpacing: 1)),
                const SizedBox(height: 12),
                const Text('Seat capacity', style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 8),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 4, label: Text('4')),
                    ButtonSegment(value: 8, label: Text('8')),
                    ButtonSegment(value: 10, label: Text('10')),
                    ButtonSegment(value: 12, label: Text('12')),
                  ],
                  selected: <int>{capacity},
                  onSelectionChanged: (values) => setSheetState(() => capacity = values.first),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Partner Seats', style: TextStyle(color: Colors.white)),
                  subtitle: const Text('Show two extra seats above the main seats',
                      style: TextStyle(color: Colors.white60, fontSize: 11)),
                  value: partner,
                  onChanged: (value) => setSheetState(() => partner = value),
                ),
                SizedBox(width: double.infinity, child: FilledButton(
                  onPressed: () async {
                    Navigator.pop(sheetContext);
                    await _configureAudioSeats(capacity: capacity, partnerEnabled: partner);
                  },
                  child: const Text('SAVE LAYOUT'),
                )),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _audioLuxuryChair({
    required bool active,
    required bool locked,
    String avatarUrl = '',
  }) {
    return SizedBox(
      width: 76,
      height: 74,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Image.network(
            _audioSeatChairAssetUrl,
            width: 76,
            height: 74,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
          if (active && avatarUrl.startsWith('http'))
            Positioned(
              top: 8,
              child: Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: const ui.Color(0xFFFFD7F2), width: 1.5),
                  boxShadow: const [BoxShadow(color: ui.Color(0x887D3D91), blurRadius: 7)],
                ),
                child: ClipOval(
                  child: Image.network(avatarUrl, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const ColoredBox(color: ui.Color(0xFFB78BCF))),
                ),
              ),
            ),
          if (locked && !active)
            const Positioned(top: 3, right: 2,
              child: Icon(Icons.lock_rounded, color: Colors.white, size: 12)),
        ],
      ),
    );
  }

  // Audio-room seat UI is backed by the room seat snapshot RPC.
  Widget _audioSeatStage() {
    final seats = <Map<String, dynamic>>[];
    // Partner seats are rendered first so they occupy the dedicated top row.
    if (_audioPartnerSeatsEnabled) {
      for (var n = 13; n <= 14; n++) {
        seats.add(_guestSeats.firstWhere(
          (row) => (row['seat_number'] as num?)?.toInt() == n,
          orElse: () => <String, dynamic>{'seat_number': n},
        ));
      }
    }
    for (var n = 1; n <= _audioSeatCapacity; n++) {
      seats.add(_guestSeats.firstWhere(
        (row) => (row['seat_number'] as num?)?.toInt() == n,
        orElse: () => <String, dynamic>{'seat_number': n},
      ));
    }
    Widget buildSeatTile(Map<String, dynamic> seat) {
      final number = (seat['seat_number'] as num?)?.toInt() ?? 1;
      final active = seat['seat_status'] == 'occupied' || seat['seat_status'] == 'muted';
      final hostSeat = seat['user_id']?.toString() == _roomOwnerId;
      final enabled = hostSeat || seat['is_enabled'] == true;
      final locked = hostSeat || seat['is_locked'] == true;
      final name = active
          ? (seat['display_name'] ?? (hostSeat ? _hostDisplayName : 'Guest')).toString()
          : 'Open Seat';
      final avatar = (seat['avatar_url'] ?? (hostSeat ? _hostAvatarUrl : null))?.toString() ?? '';
      final seatUserId = seat['user_id']?.toString();
      final speaking = active && (seatUserId == _myId
          ? (_lk?.localParticipant?.isSpeaking == true)
          : (_lk?.remoteParticipants[seatUserId]?.isSpeaking == true));
      // Room music is host-controlled, so its activity belongs to the host's seat.
      final seatAudioActive = speaking || (active && hostSeat && _roomMusicPlaying);
      final emojiId = seat['seat_emoji_id'];
      Map<String, dynamic>? emoji;
      for (final item in _seatEmojis) {
        if (item['id'].toString() == emojiId?.toString()) { emoji = item; break; }
      }
      return SizedBox(width: 76, child: Column(mainAxisSize: MainAxisSize.min, children: [
        InkWell(
          onTap: _isHost
              ? () => _showHostSeatOptions(seat)
              : active
                  ? () {
                      final seatedUserId = seat['user_id']?.toString();
                      if (seatedUserId == _myId) {
                        _openSeatEmojiPicker(number);
                      } else if (seatedUserId != null && seatedUserId.isNotEmpty) {
                        _openGiftPanel(receiverId: seatedUserId, receiverName: name);
                      }
                    }
                  : null,
          child: Stack(alignment: Alignment.center, children: [
            _AudioSeatActivityRing(
              active: seatAudioActive,
              accent: _audioSeatIndicatorColors[(number - 1) % _audioSeatIndicatorColors.length],
              secondary: _audioSeatIndicatorSecondaryColors[(number - 1) % _audioSeatIndicatorSecondaryColors.length],
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: seatAudioActive ? const ui.Color(0xFF75F4D4) : Colors.transparent,
                    width: seatAudioActive ? 2.2 : 0,
                  ),
                ),
                child: _audioLuxuryChair(
                  active: active,
                  locked: locked,
                  avatarUrl: avatar,
                ),
              ),
            ),
            if (active && emoji != null && _activeSeatEmojiIds[number] == int.tryParse(emoji['id'].toString()))
              Positioned.fill(
                child: IgnorePointer(
                  child: OverflowBox(
                    alignment: Alignment.center,
                    minWidth: 64,
                    maxWidth: 64,
                    minHeight: 64,
                    maxHeight: 64,
                    child: _SeatEmojiPlayback(
                      key: ValueKey('seat-$number-emoji-${emoji['id']}'),
                      imageUrl: _seatEmojiUrl(emoji),
                      displayName: (emoji['display_name'] ?? '').toString(),
                      size: 52,
                    ),
                  ),
                ),
              ),
                        Positioned(left: 1, top: 1, child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: const ui.Color(0xCC4A3B68),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const ui.Color(0xFFB9A6E5), width: .7),
              ),
              child: Text('$number', style: const TextStyle(
                color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900)),
            )),
            if (active && (seat['prime_badge'] ?? '').toString().isNotEmpty)
              Positioned(left: 0, bottom: 0, child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [ui.Color(0xFFFFE9A8), ui.Color(0xFFD49A38)]),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const ui.Color(0xFFFFF4D6), width: .6),
                ),
                child: Text(seat['prime_badge'].toString().toUpperCase(),
                  style: const TextStyle(color: ui.Color(0xFF39233F), fontSize: 6, fontWeight: FontWeight.w900)),
              )),
            if (active && (seat['is_host_muted'] == true || seat['is_audio_enabled'] == false))
              Positioned(right: 0, top: 0, child: Container(
                width: 22, height: 22,
                decoration: BoxDecoration(color: const ui.Color(0xEEB32635), shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.2),
                  boxShadow: const [BoxShadow(color: ui.Color(0x99000000), blurRadius: 5)]),
                child: const Icon(Icons.mic_off_rounded, color: Colors.white, size: 13),
              )),

          ]),
        ),
        const SizedBox(height: 1),
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900,
            shadows: [Shadow(color: ui.Color(0xDD12091D), blurRadius: 5)])),
        if (active && _seatGiftOverlays.containsKey(seatUserId))
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const ZoonlCurrencyIcon(kind: ZoonlCurrencyKind.coins, size: 10),
              const SizedBox(width: 2),
              Text(
                ((_seatGiftOverlays[seatUserId]!['seat_total_coins'] ??
                  _seatGiftOverlays[seatUserId]!['total_coins'] ?? 0).toString()),
                style: const TextStyle(color: ui.Color(0xFFFFE39A), fontSize: 8, fontWeight: FontWeight.w900),
              ),
            ]),
          ),
        if (active && seat['is_audio_enabled'] == false)
          const Text('MUTED', style: TextStyle(color: ui.Color(0xFFB9A6E5), fontSize: 7, fontWeight: FontWeight.w900)),
        if (_isHost && !hostSeat && active)
          Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              tooltip: seat['is_host_muted'] == true ? 'Allow microphone' : 'Mute guest microphone',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 25, height: 24),
              padding: EdgeInsets.zero,
              onPressed: () => _toggleHostGuestMute(seat),
              icon: Icon(seat['is_host_muted'] == true ? Icons.mic_off_rounded : Icons.mic_rounded,
                color: seat['is_host_muted'] == true ? Colors.redAccent : const ui.Color(0xFF8CEBFF), size: 16),
            ),
            IconButton(
              tooltip: 'Remove guest from seat',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 25, height: 24),
              padding: EdgeInsets.zero,
              onPressed: () => _removeAudioGuest(seat),
              icon: const Icon(Icons.person_remove_alt_1_rounded, color: ui.Color(0xFFFFB2A8), size: 16),
            ),
          ]),

      ]));
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: const ui.Color(0x1A6C568A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const ui.Color(0x22FFE0A0)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_isHost)
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 24, height: 16),
              padding: EdgeInsets.zero,
              tooltip: 'Seat layout',
              onPressed: _showAudioSeatLayoutPicker,
              icon: const Icon(Icons.tune_rounded, color: ui.Color(0xFFB9A6E5), size: 14),
            ),
          ),
        if (_audioPartnerSeatsEnabled) ...[
          const SizedBox(height: 2),
          const Text('PARTNER DUO', style: TextStyle(
            color: ui.Color(0xFFB9A6E5), fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
          const SizedBox(height: 1),
          Row(mainAxisAlignment: MainAxisAlignment.center, children:
            seats.where((seat) => ((seat['seat_number'] as num?)?.toInt() ?? 0) >= 13)
                .map((seat) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: buildSeatTile(seat),
                )).toList()),
          const SizedBox(height: 3),
          Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 22),
            color: const ui.Color(0x66FFE0A0)),
          const SizedBox(height: 3),
        ],
        LayoutBuilder(builder: (context, constraints) {
          final mainSeats = seats.where((seat) =>
              ((seat['seat_number'] as num?)?.toInt() ?? 99) <= _audioSeatCapacity).toList();
          return GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
            childAspectRatio: .76,
            children: mainSeats.map(buildSeatTile).toList(),
          );
        }),
          ]),
    );
  }

  String _liveShareText() {
    final roomId = _roomId ?? '';
    final roomName = _roomName.isNotEmpty ? _roomName : _hostDisplayName;
    return 'Join my ZOONL LIVE broadcast: $roomName\\nRoom ID: $roomId\\nOpen ZOONL LIVE to watch.';
  }

  Future<void> _shareLiveToWhatsApp() async {
    final text = Uri.encodeComponent(_liveShareText());
    final uri = Uri.parse('https://wa.me/?text=$text');
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) _showMessage('WhatsApp share could not be opened.');
    } catch (error) {
      _showMessage('WhatsApp share failed: ${_readable(error)}');
    }
  }

  Future<void> _shareLiveToFriends() async {
    final uid = _myId;
    if (uid == null || _roomId == null) return;
    try {
      final edges = await _supabase.from('friendships')
          .select('user_one,user_two')
          .or('user_one.eq.$uid,user_two.eq.$uid');
      final friendIds = <String>{};
      for (final edge in edges as List) {
        final row = Map<String, dynamic>.from(edge);
        final other = row['user_one']?.toString() == uid
            ? row['user_two']?.toString() : row['user_one']?.toString();
        if (other != null && other.isNotEmpty) friendIds.add(other);
      }
      if (friendIds.isEmpty) {
        _showMessage('Your ZOONL Friend list is empty.');
        return;
      }
      final profiles = await _supabase.from('user_public_profiles')
          .select('user_id,display_name,username,avatar_url,zoonl_id')
          .inFilter('user_id', friendIds.toList())
          .order('display_name');
      final friends = List<Map<String, dynamic>>.from(
          (profiles as List).map((e) => Map<String, dynamic>.from(e)));
      if (!mounted) return;
      final selected = <String>{};
      final confirmed = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const ui.Color(0xFF241832),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) => SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 12, 14,
                14 + MediaQuery.of(context).viewInsets.bottom),
              child: SizedBox(
                height: math.min(MediaQuery.of(context).size.height * .68, 520),
                child: Column(children: [
                  Container(width: 40, height: 4,
                    decoration: BoxDecoration(color: Colors.white38,
                      borderRadius: BorderRadius.circular(5))),
                  const SizedBox(height: 12),
                  const Text('SHARE TO ZOONL FRIENDS',
                    style: TextStyle(color: ui.Color(0xFFFFE0A0),
                      fontWeight: FontWeight.w900, fontSize: 14)),
                  const SizedBox(height: 8),
                  Expanded(child: ListView.builder(
                    itemCount: friends.length,
                    itemBuilder: (_, index) {
                      final friend = friends[index];
                      final id = friend['user_id'].toString();
                      final avatar = friend['avatar_url']?.toString() ?? '';
                      final name = (friend['display_name'] ??
                        friend['username'] ?? 'ZOONL Friend').toString();
                      return CheckboxListTile(
                        value: selected.contains(id),
                        activeColor: const ui.Color(0xFFB66BE8),
                        checkColor: Colors.white,
                        title: Text(name, style: const TextStyle(color: Colors.white)),
                        subtitle: Text('ID ${friend['zoonl_id'] ?? 'Pending'}',
                          style: const TextStyle(color: Colors.white60, fontSize: 10)),
                        secondary: CircleAvatar(
                          backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
                          child: avatar.startsWith('http') ? null :
                            const Icon(Icons.person, color: Colors.white)),
                        onChanged: (value) => setSheetState(() {
                          if (value == true) { selected.add(id); }
                          else { selected.remove(id); }
                        }),
                      );
                    },
                  )),
                  SizedBox(width: double.infinity, child: FilledButton.icon(
                    onPressed: selected.isEmpty ? null :
                      () => Navigator.pop(sheetContext, true),
                    icon: const Icon(Icons.send_rounded),
                    label: Text('SHARE TO INBOX (${selected.length})'),
                  )),
                ]),
              ),
            ),
          ),
        ),
      );
      if (confirmed != true || selected.isEmpty) return;
      final room = await _supabase.from('live_rooms')
          .select('id,room_name,room_type,poster_url,is_live')
          .eq('id', _roomId!)
          .maybeSingle();
      if (room == null || room['is_live'] != true) {
        _showMessage('This Live has already ended.');
        return;
      }
      final profile = await _supabase.from('user_public_profiles')
          .select('display_name,username,avatar_url,zoonl_id')
          .eq('user_id', uid).maybeSingle();
      final payload = <String, dynamic>{
        'room_id': _roomId,
        'room_name': room['room_name'] ?? _roomName,
        'room_type': room['room_type'] ?? _selectedRoomType,
        'poster_url': room['poster_url'],
        'host_name': profile?['display_name'] ?? profile?['username'] ?? _hostDisplayName,
        'host_avatar': profile?['avatar_url'] ?? _hostAvatarUrl,
        'zoonl_id': profile?['zoonl_id'],
        'host_id': uid,
      };
      final message = 'ZOONL_LIVE_SHARE:${jsonEncode(payload)}';
      await _supabase.from('private_messages').insert(selected.map((friendId) => {
        'sender_id': uid,
        'receiver_id': friendId,
        'message': message,
        'message_type': 'text',
      }).toList());
      _showMessage('Live profile and cover shared to ${selected.length} ZOONL Friend inbox(es).');
    } catch (error) {
      _showMessage('Friend sharing failed: ${_readable(error)}');
    }
  }

  Future<void> _showLiveShareSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const ui.Color(0xFF241832),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('SHARE LIVE ROOM',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
          ListTile(
            leading: const Icon(Icons.people_alt_rounded, color: ui.Color(0xFFE5C5FF)),
            title: const Text('Share to ZOONL Friends', style: TextStyle(color: Colors.white)),
            onTap: () { Navigator.pop(sheetContext); _shareLiveToFriends(); },
          ),
          ListTile(
            leading: const Icon(Icons.chat_rounded, color: ui.Color(0xFF7FE0B7)),
            title: const Text('WhatsApp Share', style: TextStyle(color: Colors.white)),
            onTap: () { Navigator.pop(sheetContext); _shareLiveToWhatsApp(); },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Future<void> _showMoreToolsSheet() async {
    final actions = <({IconData icon, String title, VoidCallback run})>[
      if (_selectedRoomType == 'audio')
        (icon: Icons.wallpaper_rounded, title: 'Audio Theme', run: _openAudioThemePicker),
      (icon: _microphoneEnabled ? Icons.mic_off_rounded : Icons.mic_rounded,
        title: _microphoneEnabled ? 'Mute Microphone' : 'Unmute Microphone',
        run: _toggleMicrophone),
      if (_selectedRoomType == 'video')
        (icon: Icons.auto_awesome_rounded, title: 'Beauty Filter', run: _openLiveFilterSettings),
      (icon: Icons.stars_rounded, title: 'Stars & History',
        run: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(
          builder: (_) => const StreamerProgressScreen()))),
      (icon: Icons.share_rounded, title: 'Share to ZOONL Friends', run: _shareLiveToFriends),
      (icon: Icons.chat_rounded, title: 'WhatsApp Share', run: _shareLiveToWhatsApp),
      (icon: Icons.shield_rounded, title: 'Room Privacy', run: _showPrivacySettings),
      (icon: Icons.person_add_alt_1_rounded, title: 'Invite Viewer', run: _showPrivateRoomInvite),
      if (_selectedRoomType == 'video')
        (icon: Icons.flip_camera_android_rounded, title: 'Flip Camera', run: _flipLiveCamera),
      if (_selectedRoomType == 'video')
        (icon: _cameraEnabled ? Icons.videocam_off_rounded : Icons.videocam_rounded,
          title: _cameraEnabled ? 'Turn Camera Off' : 'Turn Camera On', run: _toggleCamera),
      (icon: Icons.message_rounded, title: 'Open Chat', run: () => _liveChatFocus.requestFocus()),
    ];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const ui.Color(0xFF241832),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 40, height: 4,
              decoration: BoxDecoration(color: Colors.white38,
                borderRadius: BorderRadius.circular(5))),
            const SizedBox(height: 12),
            const Text('MORE LIVE TOOLS', style: TextStyle(
              color: ui.Color(0xFFFFE0A0), fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Flexible(child: ListView(
              shrinkWrap: true,
              children: actions.map((item) => ListTile(
                dense: true,
                leading: Icon(item.icon, color: const ui.Color(0xFFE4C8FF)),
                title: Text(item.title, style: const TextStyle(color: Colors.white)),
                trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                onTap: () {
                  Navigator.pop(sheetContext);
                  item.run();
                },
              )).toList(),
            )),
          ]),
        ),
      ),
    );
  }

  List<Widget> _hostControls() {
    return [
      if (_selectedRoomType == 'audio')
        _imageControl(
          label: _microphoneEnabled ? 'Unmute' : 'Mute',
          assetPath: 'Profile frame live broad/1797410719602.png',
          size: 40,
          onTap: _toggleMicrophone,
        ),
      _imageControl(label: 'Gifts', assetPath: '3D home design all folder/1796822709231.png', onTap: _openGiftPanel),
      _imageControl(label: 'Music', assetPath: '3D home design all folder/1797492667154.png', size: 40, onTap: _openRoomMusicPanel),
      _chatFolderControl(),
      _imageControl(label: 'Share', assetPath: 'Profile frame live broad/1797410715492.png', size: 40, onTap: _showLiveShareSheet),
      _imageControl(label: _pendingCallRequests.isEmpty ? 'Call' : 'Call ${_pendingCallRequests.length}', assetPath: '3D home design all folder/1797492660008.png', size: 40, onTap: _openCallControlPanel),
      if (_selectedRoomType == 'video') _imageControl(label: 'PK', assetPath: '3D home design all folder/1796822922687.png', size: 40, onTap: _openPkBattle),
      _imageControl(label: 'More', assetPath: '3D home design all folder/1797492663947.png', size: 40, onTap: _showMoreToolsSheet),
      _imageControl(label: 'End', assetPath: '3D home design all folder/1797492655940.png', size: 40, onTap: _endLive),
    ];
  }

  List<Widget> _viewerControls() {
    if (_isGuest) {
      return [
        _imageControl(label: 'Gifts', assetPath: '3D home design all folder/1796822709231.png', onTap: _openGiftPanel),
        _imageControl(label: 'Music', assetPath: '3D home design all folder/1797492667154.png', size: 40, onTap: _openRoomMusicPanel),
        _chatFolderControl(),
        _imageControl(label: 'Share', assetPath: 'Profile frame live broad/1797410715492.png', size: 40, onTap: _showLiveShareSheet),
        if (_selectedRoomType == 'audio')
          _imageControl(label: _microphoneEnabled ? 'Unmute' : 'Mute',
            assetPath: 'Profile frame live broad/1797410719602.png', size: 40, onTap: _toggleMicrophone),
        _imageControl(label: 'More', assetPath: '3D home design all folder/1797492663947.png', size: 40, onTap: _showMoreToolsSheet),
        _control(icon: Icons.power_settings_new_rounded, label: 'Leave', color: const ui.Color(0x995D496F), onTap: _leaveViewer),
      ];
    }
    return [
      _imageControl(label: 'Gifts', assetPath: '3D home design all folder/1796822709231.png', onTap: _openGiftPanel),
      _imageControl(label: 'Music', assetPath: '3D home design all folder/1797492667154.png', size: 40, onTap: _openRoomMusicPanel),
      _chatFolderControl(),
      _imageControl(label: 'Share', assetPath: 'Profile frame live broad/1797410715492.png', size: 40, onTap: _showLiveShareSheet),
      if (_selectedRoomType == 'audio' && _guestCallOpen) _imageControl(label: 'Call / Join', assetPath: '3D home design all folder/1797492660008.png', size: 40, onTap: _requestLiveCall),
      if (_selectedRoomType != 'audio' && _guestCallOpen && !_isGuest)
        _imageControl(label: 'Call', assetPath: '3D home design all folder/1797492660008.png', size: 40, onTap: _openCallControlPanel),
      _imageControl(label: 'More', assetPath: '3D home design all folder/1797492663947.png', size: 40, onTap: _showMoreToolsSheet),
      _control(icon: Icons.exit_to_app, label: 'Leave', color: Colors.red, onTap: _leaveViewer),
    ];
  }

}